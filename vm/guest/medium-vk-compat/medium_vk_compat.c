/*
 * medium_vk_compat: a Vulkan layer for the Medium VM (Venus → KosmicKrisp/MoltenVK on Metal).
 *
 * Metal has no geometry shaders, no wireframe fill and no transform feedback, so the host
 * drivers report geometryShader, fillModeNonSolid and VK_EXT_transform_feedback as missing.
 * DXVK (D3D10/11) and wined3d refuse to offer D3D feature level 10+ without them, although most
 * games never use any of the three. This layer reports them as present and keeps them away
 * from the driver:
 *
 *  - geometryShader / fillModeNonSolid / transformFeedback + geometryStreams read as VK_TRUE;
 *    VK_EXT_transform_feedback is listed as a device extension, with conservative limits.
 *  - vkCreateDevice: the faked features and the extension are removed before the driver sees them.
 *  - vkCreateGraphicsPipelines: a pipeline with a geometry stage, or whose shaders use transform
 *    feedback, fails with VK_ERROR_FEATURE_NOT_PRESENT (DXVK then skips draws that need it);
 *    wireframe/point fill becomes solid fill; rasterization-stream info is dropped.
 *  - The transform feedback commands are no-ops; transform feedback query pools become occlusion
 *    pools (their results read as zero primitives written).
 *
 * Enabled only when MEDIUM_VK_COMPAT=1 (set by medium-wine). Never claims anything to the driver.
 */
#include <vulkan/vulkan.h>
#include <vulkan/vk_layer.h>
#include <pthread.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>

#define EXPORT __attribute__((visibility("default")))
#define XFB_NAME VK_EXT_TRANSFORM_FEEDBACK_EXTENSION_NAME

/* ---- dispatch bookkeeping: keyed by the loader's dispatch pointer ---- */

typedef void *Key;
static Key key_of(const void *h) { return *(void *const *)h; }

typedef struct Inst {
    Key key;
    VkInstance handle;
    PFN_vkGetInstanceProcAddr gipa;
    PFN_vkDestroyInstance DestroyInstance;
    PFN_vkGetPhysicalDeviceFeatures GetFeatures;
    PFN_vkGetPhysicalDeviceFeatures2 GetFeatures2;
    PFN_vkGetPhysicalDeviceProperties2 GetProperties2;
    PFN_vkEnumerateDeviceExtensionProperties EnumDevExt;
    struct Inst *next;
} Inst;

typedef struct Dev {
    Key key;
    VkDevice handle;
    PFN_vkGetDeviceProcAddr gdpa;
    PFN_vkDestroyDevice DestroyDevice;
    PFN_vkCreateGraphicsPipelines CreateGraphicsPipelines;
    PFN_vkCreateShaderModule CreateShaderModule;
    PFN_vkDestroyShaderModule DestroyShaderModule;
    PFN_vkCreateQueryPool CreateQueryPool;
    PFN_vkCmdBeginQuery CmdBeginQuery;
    PFN_vkCmdEndQuery CmdEndQuery;
    struct Dev *next;
} Dev;

/* Shader modules that use transform feedback (SPIR-V capability) or are geometry shaders. */
typedef struct Mod { VkShaderModule m; int bad; struct Mod *next; } Mod;

static pthread_mutex_t lock = PTHREAD_MUTEX_INITIALIZER;
static Inst *insts;
static Dev *devs;
static Mod *mods;

static Inst *inst_for(const void *h) {
    Key k = key_of(h); Inst *i;
    pthread_mutex_lock(&lock);
    for (i = insts; i && i->key != k; i = i->next) {}
    pthread_mutex_unlock(&lock);
    return i;
}
static Dev *dev_for(const void *h) {
    Key k = key_of(h); Dev *d;
    pthread_mutex_lock(&lock);
    for (d = devs; d && d->key != k; d = d->next) {}
    pthread_mutex_unlock(&lock);
    return d;
}
static int mod_bad(VkShaderModule m) {
    int bad = 0; Mod *x;
    pthread_mutex_lock(&lock);
    for (x = mods; x; x = x->next) if (x->m == m) { bad = x->bad; break; }
    pthread_mutex_unlock(&lock);
    return bad;
}

/* pNext helpers */
static void *find_struct(const void *chain, VkStructureType t) {
    for (VkBaseOutStructure *s = (VkBaseOutStructure *)chain; s; s = s->pNext)
        if (s->sType == t) return s;
    return NULL;
}

/* ---- instance level ---- */

static void fake_features(VkPhysicalDeviceFeatures *f) {
    f->geometryShader = VK_TRUE;
    f->fillModeNonSolid = VK_TRUE;
}

static VKAPI_ATTR void VKAPI_CALL GetPhysicalDeviceFeatures(VkPhysicalDevice pd, VkPhysicalDeviceFeatures *f) {
    inst_for(pd)->GetFeatures(pd, f);
    fake_features(f);
}

/* Unlinks a struct of type t from a chain; returns it and its predecessor for relinking. */
static VkBaseOutStructure *unlink_struct(void *head, VkStructureType t, VkBaseOutStructure **prev_out) {
    VkBaseOutStructure *prev = (VkBaseOutStructure *)head;
    for (VkBaseOutStructure *s = prev->pNext; s; prev = s, s = s->pNext)
        if (s->sType == t) { prev->pNext = s->pNext; *prev_out = prev; return s; }
    return NULL;
}
static void relink(VkBaseOutStructure *prev, VkBaseOutStructure *s) {
    if (s) { s->pNext = prev->pNext; prev->pNext = s; }
}

static VKAPI_ATTR void VKAPI_CALL GetPhysicalDeviceFeatures2(VkPhysicalDevice pd, VkPhysicalDeviceFeatures2 *f) {
    VkBaseOutStructure *prev = NULL;
    VkBaseOutStructure *xfb = unlink_struct(f, VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_TRANSFORM_FEEDBACK_FEATURES_EXT, &prev);
    inst_for(pd)->GetFeatures2(pd, f);
    relink(prev, xfb);
    fake_features(&f->features);
    if (xfb) {
        VkPhysicalDeviceTransformFeedbackFeaturesEXT *x = (void *)xfb;
        x->transformFeedback = VK_TRUE;
        x->geometryStreams = VK_TRUE;
    }
}

static VKAPI_ATTR void VKAPI_CALL GetPhysicalDeviceProperties2(VkPhysicalDevice pd, VkPhysicalDeviceProperties2 *p) {
    VkBaseOutStructure *prev = NULL;
    VkBaseOutStructure *xfb = unlink_struct(p, VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_TRANSFORM_FEEDBACK_PROPERTIES_EXT, &prev);
    inst_for(pd)->GetProperties2(pd, p);
    relink(prev, xfb);
    if (xfb) {
        /* D3D11 stream-output minimums: 4 buffers, 4 streams. */
        VkPhysicalDeviceTransformFeedbackPropertiesEXT *x = (void *)xfb;
        x->maxTransformFeedbackStreams = 4;
        x->maxTransformFeedbackBuffers = 4;
        x->maxTransformFeedbackBufferSize = UINT32_MAX;
        x->maxTransformFeedbackStreamDataSize = 512;
        x->maxTransformFeedbackBufferDataSize = 512;
        x->maxTransformFeedbackBufferDataStride = 2048;
        x->transformFeedbackQueries = VK_TRUE;
        x->transformFeedbackStreamsLinesTriangles = VK_FALSE;
        x->transformFeedbackRasterizationStreamSelect = VK_FALSE;
        x->transformFeedbackDraw = VK_TRUE;
    }
}

static VKAPI_ATTR VkResult VKAPI_CALL EnumerateDeviceExtensionProperties(
        VkPhysicalDevice pd, const char *layer, uint32_t *count, VkExtensionProperties *props) {
    if (layer) {
        if (!strcmp(layer, "VK_LAYER_MEDIUM_compat")) { *count = 0; return VK_SUCCESS; }
        return inst_for(pd)->EnumDevExt(pd, layer, count, props);
    }
    Inst *in = inst_for(pd);
    uint32_t n = 0;
    VkResult r = in->EnumDevExt(pd, NULL, &n, NULL);
    if (r != VK_SUCCESS) return r;
    VkExtensionProperties *all = calloc(n + 1, sizeof *all);
    if (!all) return VK_ERROR_OUT_OF_HOST_MEMORY;
    r = in->EnumDevExt(pd, NULL, &n, all);
    if (r < 0) { free(all); return r; }
    int has = 0;
    for (uint32_t i = 0; i < n; i++) if (!strcmp(all[i].extensionName, XFB_NAME)) has = 1;
    if (!has) {
        strcpy(all[n].extensionName, XFB_NAME);
        all[n].specVersion = VK_EXT_TRANSFORM_FEEDBACK_SPEC_VERSION;
        n++;
    }
    if (!props) { *count = n; free(all); return VK_SUCCESS; }
    uint32_t c = *count < n ? *count : n;
    memcpy(props, all, c * sizeof *all);
    *count = c;
    free(all);
    return c < n ? VK_INCOMPLETE : VK_SUCCESS;
}

static VKAPI_ATTR VkResult VKAPI_CALL CreateInstance(const VkInstanceCreateInfo *ci,
        const VkAllocationCallbacks *a, VkInstance *out) {
    VkLayerInstanceCreateInfo *li = (VkLayerInstanceCreateInfo *)ci->pNext;
    while (li && !(li->sType == VK_STRUCTURE_TYPE_LOADER_INSTANCE_CREATE_INFO && li->function == VK_LAYER_LINK_INFO))
        li = (VkLayerInstanceCreateInfo *)li->pNext;
    if (!li) return VK_ERROR_INITIALIZATION_FAILED;
    PFN_vkGetInstanceProcAddr gipa = li->u.pLayerInfo->pfnNextGetInstanceProcAddr;
    li->u.pLayerInfo = li->u.pLayerInfo->pNext;
    PFN_vkCreateInstance create = (PFN_vkCreateInstance)gipa(VK_NULL_HANDLE, "vkCreateInstance");
    VkResult r = create(ci, a, out);
    if (r != VK_SUCCESS) return r;
    Inst *i = calloc(1, sizeof *i);
    if (!i) return VK_ERROR_OUT_OF_HOST_MEMORY;
    i->key = key_of(*out);
    i->handle = *out;
    i->gipa = gipa;
    i->DestroyInstance = (void *)gipa(*out, "vkDestroyInstance");
    i->GetFeatures = (void *)gipa(*out, "vkGetPhysicalDeviceFeatures");
    i->GetFeatures2 = (void *)gipa(*out, "vkGetPhysicalDeviceFeatures2");
    if (!i->GetFeatures2) i->GetFeatures2 = (void *)gipa(*out, "vkGetPhysicalDeviceFeatures2KHR");
    i->GetProperties2 = (void *)gipa(*out, "vkGetPhysicalDeviceProperties2");
    if (!i->GetProperties2) i->GetProperties2 = (void *)gipa(*out, "vkGetPhysicalDeviceProperties2KHR");
    i->EnumDevExt = (void *)gipa(*out, "vkEnumerateDeviceExtensionProperties");
    pthread_mutex_lock(&lock);
    i->next = insts; insts = i;
    pthread_mutex_unlock(&lock);
    return VK_SUCCESS;
}

static VKAPI_ATTR void VKAPI_CALL DestroyInstance(VkInstance inst, const VkAllocationCallbacks *a) {
    if (!inst) return;
    Key k = key_of(inst);
    pthread_mutex_lock(&lock);
    Inst **pp = &insts, *i = NULL;
    for (; *pp; pp = &(*pp)->next) if ((*pp)->key == k) { i = *pp; *pp = i->next; break; }
    pthread_mutex_unlock(&lock);
    if (i) { i->DestroyInstance(inst, a); free(i); }
}

/* ---- device level ---- */

static VKAPI_ATTR VkResult VKAPI_CALL CreateDevice(VkPhysicalDevice pd, const VkDeviceCreateInfo *ci,
        const VkAllocationCallbacks *a, VkDevice *out) {
    VkLayerDeviceCreateInfo *li = (VkLayerDeviceCreateInfo *)ci->pNext;
    while (li && !(li->sType == VK_STRUCTURE_TYPE_LOADER_DEVICE_CREATE_INFO && li->function == VK_LAYER_LINK_INFO))
        li = (VkLayerDeviceCreateInfo *)li->pNext;
    if (!li) return VK_ERROR_INITIALIZATION_FAILED;
    PFN_vkGetInstanceProcAddr gipa = li->u.pLayerInfo->pfnNextGetInstanceProcAddr;
    PFN_vkGetDeviceProcAddr gdpa = li->u.pLayerInfo->pfnNextGetDeviceProcAddr;
    li->u.pLayerInfo = li->u.pLayerInfo->pNext;
    Inst *in = inst_for(pd);
    PFN_vkCreateDevice create = (PFN_vkCreateDevice)gipa(in->handle, "vkCreateDevice");

    /* What the driver really has, so only faked bits get cleared. */
    VkPhysicalDeviceFeatures real;
    in->GetFeatures(pd, &real);
    uint32_t n = 0;
    in->EnumDevExt(pd, NULL, &n, NULL);
    VkExtensionProperties *ext = calloc(n ? n : 1, sizeof *ext);
    in->EnumDevExt(pd, NULL, &n, ext);
    int real_xfb = 0;
    for (uint32_t k = 0; k < n; k++) if (!strcmp(ext[k].extensionName, XFB_NAME)) real_xfb = 1;
    free(ext);

    /* Copy of the create info. Its pNext chain belongs to the caller: edits there are
     * temporary and undone right after the driver call. */
    VkDeviceCreateInfo c = *ci;
    const char **names = calloc(ci->enabledExtensionCount + 1, sizeof *names);
    if (!names) return VK_ERROR_OUT_OF_HOST_MEMORY;
    uint32_t m = 0;
    for (uint32_t k = 0; k < ci->enabledExtensionCount; k++)
        if (real_xfb || strcmp(ci->ppEnabledExtensionNames[k], XFB_NAME)) names[m++] = ci->ppEnabledExtensionNames[k];
    c.ppEnabledExtensionNames = names;
    c.enabledExtensionCount = m;

    VkPhysicalDeviceFeatures f1;
    if (ci->pEnabledFeatures) {
        f1 = *ci->pEnabledFeatures;
        if (!real.geometryShader) f1.geometryShader = VK_FALSE;
        if (!real.fillModeNonSolid) f1.fillModeNonSolid = VK_FALSE;
        c.pEnabledFeatures = &f1;
    }
    VkBaseOutStructure *xfb_prev = NULL, *xfb = NULL;
    if (!real_xfb) xfb = unlink_struct(&c, VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_TRANSFORM_FEEDBACK_FEATURES_EXT, &xfb_prev);
    VkPhysicalDeviceFeatures2 *f2 = find_struct(c.pNext, VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_FEATURES_2);
    VkBool32 gs = VK_FALSE, fm = VK_FALSE;
    if (f2) {
        gs = f2->features.geometryShader; fm = f2->features.fillModeNonSolid;
        if (!real.geometryShader) f2->features.geometryShader = VK_FALSE;
        if (!real.fillModeNonSolid) f2->features.fillModeNonSolid = VK_FALSE;
    }

    VkResult r = create(pd, &c, a, out);

    if (f2) { f2->features.geometryShader = gs; f2->features.fillModeNonSolid = fm; }
    if (xfb && xfb_prev != (VkBaseOutStructure *)&c) relink(xfb_prev, xfb);
    free(names);
    if (r != VK_SUCCESS) return r;

    Dev *d = calloc(1, sizeof *d);
    if (!d) return VK_ERROR_OUT_OF_HOST_MEMORY;
    d->key = key_of(*out);
    d->handle = *out;
    d->gdpa = gdpa;
#define G(f) d->f = (void *)gdpa(*out, "vk" #f)
    G(DestroyDevice); G(CreateGraphicsPipelines); G(CreateShaderModule); G(DestroyShaderModule);
    G(CreateQueryPool); G(CmdBeginQuery); G(CmdEndQuery);
#undef G
    pthread_mutex_lock(&lock);
    d->next = devs; devs = d;
    pthread_mutex_unlock(&lock);
    return VK_SUCCESS;
}

static VKAPI_ATTR void VKAPI_CALL DestroyDevice(VkDevice dev, const VkAllocationCallbacks *a) {
    if (!dev) return;
    Key k = key_of(dev);
    pthread_mutex_lock(&lock);
    Dev **pp = &devs, *d = NULL;
    for (; *pp; pp = &(*pp)->next) if ((*pp)->key == k) { d = *pp; *pp = d->next; break; }
    pthread_mutex_unlock(&lock);
    if (d) { d->DestroyDevice(dev, a); free(d); }
}

/* SPIR-V scan: OpCapability Geometry(2)/GeometryStreams(54)/TransformFeedback(53),
 * or OpEntryPoint with ExecutionModel Geometry(3). */
static int spirv_bad(const uint32_t *w, size_t words) {
    if (words < 5 || w[0] != 0x07230203) return 0;
    for (size_t i = 5; i < words;) {
        uint32_t op = w[i] & 0xffff, len = w[i] >> 16;
        if (!len || i + len > words) break;
        if (op == 17 && len >= 2 && (w[i + 1] == 2 || w[i + 1] == 53 || w[i + 1] == 54)) return 1;
        if (op == 15 && len >= 2 && w[i + 1] == 3) return 1;
        if (op == 54) break; /* OpFunction: capabilities and entry points come before */
        i += len;
    }
    return 0;
}

static VKAPI_ATTR VkResult VKAPI_CALL CreateShaderModule(VkDevice dev, const VkShaderModuleCreateInfo *ci,
        const VkAllocationCallbacks *a, VkShaderModule *out) {
    Dev *d = dev_for(dev);
    VkResult r = d->CreateShaderModule(dev, ci, a, out);
    if (r == VK_SUCCESS && spirv_bad(ci->pCode, ci->codeSize / 4)) {
        Mod *m = calloc(1, sizeof *m);
        if (m) {
            m->m = *out; m->bad = 1;
            pthread_mutex_lock(&lock);
            m->next = mods; mods = m;
            pthread_mutex_unlock(&lock);
        }
    }
    return r;
}

static VKAPI_ATTR void VKAPI_CALL DestroyShaderModule(VkDevice dev, VkShaderModule sm, const VkAllocationCallbacks *a) {
    pthread_mutex_lock(&lock);
    for (Mod **pp = &mods; *pp; pp = &(*pp)->next)
        if ((*pp)->m == sm) { Mod *x = *pp; *pp = x->next; free(x); break; }
    pthread_mutex_unlock(&lock);
    dev_for(dev)->DestroyShaderModule(dev, sm, a);
}

static int stage_bad(const VkPipelineShaderStageCreateInfo *s) {
    if (s->stage == VK_SHADER_STAGE_GEOMETRY_BIT) return 1;
    if (s->module != VK_NULL_HANDLE) return mod_bad(s->module);
    const VkShaderModuleCreateInfo *inl = find_struct(s->pNext, VK_STRUCTURE_TYPE_SHADER_MODULE_CREATE_INFO);
    return inl && spirv_bad(inl->pCode, inl->codeSize / 4);
}

static VKAPI_ATTR VkResult VKAPI_CALL CreateGraphicsPipelines(VkDevice dev, VkPipelineCache cache, uint32_t n,
        const VkGraphicsPipelineCreateInfo *ci, const VkAllocationCallbacks *a, VkPipeline *out) {
    Dev *d = dev_for(dev);
    VkResult result = VK_SUCCESS;
    /* One pipeline per call keeps the bookkeeping simple; DXVK creates them one at a time. */
    for (uint32_t i = 0; i < n; i++) {
        out[i] = VK_NULL_HANDLE;
        int bad = 0;
        for (uint32_t s = 0; s < ci[i].stageCount; s++) bad |= stage_bad(&ci[i].pStages[s]);
        if (bad) { if (result == VK_SUCCESS) result = VK_ERROR_FEATURE_NOT_PRESENT; continue; }
        VkGraphicsPipelineCreateInfo c = ci[i];
        VkPipelineRasterizationStateCreateInfo rs;
        if (ci[i].pRasterizationState) {
            rs = *ci[i].pRasterizationState;
            if (rs.polygonMode != VK_POLYGON_MODE_FILL) rs.polygonMode = VK_POLYGON_MODE_FILL;
            /* Drop VkPipelineRasterizationStateStreamCreateInfoEXT when it heads the chain
             * (DXVK puts it there); deeper occurrences are left for the driver to ignore. */
            const VkBaseInStructure *p = rs.pNext;
            while (p && p->sType == VK_STRUCTURE_TYPE_PIPELINE_RASTERIZATION_STATE_STREAM_CREATE_INFO_EXT) p = p->pNext;
            rs.pNext = p;
            c.pRasterizationState = &rs;
        }
        VkResult r = d->CreateGraphicsPipelines(dev, cache, 1, &c, a, &out[i]);
        if (r != VK_SUCCESS && result == VK_SUCCESS) result = r;
    }
    return result;
}

static VKAPI_ATTR VkResult VKAPI_CALL CreateQueryPool(VkDevice dev, const VkQueryPoolCreateInfo *ci,
        const VkAllocationCallbacks *a, VkQueryPool *out) {
    Dev *d = dev_for(dev);
    if (ci->queryType != VK_QUERY_TYPE_TRANSFORM_FEEDBACK_STREAM_EXT) return d->CreateQueryPool(dev, ci, a, out);
    VkQueryPoolCreateInfo c = *ci;
    c.queryType = VK_QUERY_TYPE_OCCLUSION;
    c.pipelineStatistics = 0;
    return d->CreateQueryPool(dev, &c, a, out);
}

/* Transform feedback commands: nothing is ever captured. */
static VKAPI_ATTR void VKAPI_CALL CmdBindTransformFeedbackBuffersEXT(VkCommandBuffer cb, uint32_t first, uint32_t n,
        const VkBuffer *b, const VkDeviceSize *o, const VkDeviceSize *s) { (void)cb; (void)first; (void)n; (void)b; (void)o; (void)s; }
static VKAPI_ATTR void VKAPI_CALL CmdBeginTransformFeedbackEXT(VkCommandBuffer cb, uint32_t first, uint32_t n,
        const VkBuffer *b, const VkDeviceSize *o) { (void)cb; (void)first; (void)n; (void)b; (void)o; }
static VKAPI_ATTR void VKAPI_CALL CmdEndTransformFeedbackEXT(VkCommandBuffer cb, uint32_t first, uint32_t n,
        const VkBuffer *b, const VkDeviceSize *o) { (void)cb; (void)first; (void)n; (void)b; (void)o; }
static VKAPI_ATTR void VKAPI_CALL CmdDrawIndirectByteCountEXT(VkCommandBuffer cb, uint32_t ic, uint32_t fi,
        VkBuffer b, VkDeviceSize o, uint32_t co, uint32_t st) { (void)cb; (void)ic; (void)fi; (void)b; (void)o; (void)co; (void)st; }
static VKAPI_ATTR void VKAPI_CALL CmdBeginQueryIndexedEXT(VkCommandBuffer cb, VkQueryPool p, uint32_t q,
        VkQueryControlFlags f, uint32_t index) {
    (void)index;
    dev_for(cb)->CmdBeginQuery(cb, p, q, f & ~VK_QUERY_CONTROL_PRECISE_BIT);
}
static VKAPI_ATTR void VKAPI_CALL CmdEndQueryIndexedEXT(VkCommandBuffer cb, VkQueryPool p, uint32_t q, uint32_t index) {
    (void)index;
    dev_for(cb)->CmdEndQuery(cb, p, q);
}

/* ---- proc addr ---- */

static PFN_vkVoidFunction dev_hook(const char *n) {
#define H(f) if (!strcmp(n, "vk" #f)) return (PFN_vkVoidFunction)f;
    H(DestroyDevice) H(CreateGraphicsPipelines) H(CreateShaderModule) H(DestroyShaderModule) H(CreateQueryPool)
    H(CmdBindTransformFeedbackBuffersEXT) H(CmdBeginTransformFeedbackEXT) H(CmdEndTransformFeedbackEXT)
    H(CmdDrawIndirectByteCountEXT) H(CmdBeginQueryIndexedEXT) H(CmdEndQueryIndexedEXT)
#undef H
    return NULL;
}

EXPORT VKAPI_ATTR PFN_vkVoidFunction VKAPI_CALL medium_GetDeviceProcAddr(VkDevice dev, const char *n) {
    if (!strcmp(n, "vkGetDeviceProcAddr")) return (PFN_vkVoidFunction)medium_GetDeviceProcAddr;
    PFN_vkVoidFunction f = dev_hook(n);
    if (f) return f;
    Dev *d = dev_for(dev);
    return d ? d->gdpa(dev, n) : NULL;
}

EXPORT VKAPI_ATTR PFN_vkVoidFunction VKAPI_CALL medium_GetInstanceProcAddr(VkInstance inst, const char *n) {
#define H(f) if (!strcmp(n, "vk" #f)) return (PFN_vkVoidFunction)f;
    H(CreateInstance) H(DestroyInstance) H(CreateDevice)
    H(GetPhysicalDeviceFeatures) H(GetPhysicalDeviceFeatures2) H(GetPhysicalDeviceProperties2)
    H(EnumerateDeviceExtensionProperties)
#undef H
    if (!strcmp(n, "vkGetPhysicalDeviceFeatures2KHR")) return (PFN_vkVoidFunction)GetPhysicalDeviceFeatures2;
    if (!strcmp(n, "vkGetPhysicalDeviceProperties2KHR")) return (PFN_vkVoidFunction)GetPhysicalDeviceProperties2;
    if (!strcmp(n, "vkGetInstanceProcAddr")) return (PFN_vkVoidFunction)medium_GetInstanceProcAddr;
    if (!strcmp(n, "vkGetDeviceProcAddr")) return (PFN_vkVoidFunction)medium_GetDeviceProcAddr;
    PFN_vkVoidFunction f = dev_hook(n);
    if (f) return f;
    if (!inst) return NULL;
    Inst *i = inst_for(inst);
    return i ? i->gipa(inst, n) : NULL;
}

EXPORT VKAPI_ATTR VkResult VKAPI_CALL medium_NegotiateLoaderLayerInterfaceVersion(VkNegotiateLayerInterface *v) {
    if (v->loaderLayerInterfaceVersion > 2) v->loaderLayerInterfaceVersion = 2;
    v->pfnGetInstanceProcAddr = medium_GetInstanceProcAddr;
    v->pfnGetDeviceProcAddr = medium_GetDeviceProcAddr;
    v->pfnGetPhysicalDeviceProcAddr = NULL;
    return VK_SUCCESS;
}
