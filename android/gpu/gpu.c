/*
 * What this phone's graphics driver can do, asked before Windows starts. Graphics.kt picks the DXVK that fits from the answer.
 *
 * Why native code: Android tells Java programs only the version of Vulkan, neither extensions nor features.
 * Built by ci/build-android-engine.sh into jniLibs (libmediumgpu.so). Without the library Medium goes on as before, with the newest DXVK.
 *
 * The answer is plain text, one thing per line: "api 1.3.284", "push 256", then "has <name>" for everything the driver has.
 * The names are DXVK's own ones, so that they match what its log says when something is missing.
 * Nothing is created on the graphics chip: an instance, some questions, and it is gone again.
 */
#include <stdarg.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <vulkan/vulkan.h>

/* Adds a line. What does not fit any more is left out, never written past the end. */
static void say(char *out, size_t size, const char *format, ...) {
    size_t at = strlen(out);
    va_list args;
    va_start(args, format);
    if (at < size) vsnprintf(out + at, size - at, format, args);
    va_end(args);
}

static int has(const VkExtensionProperties *all, uint32_t count, const char *name) {
    for (uint32_t i = 0; i < count; i++) if (!strcmp(all[i].extensionName, name)) return 1;
    return 0;
}

/* Fills `out`; 0 when there is no usable Vulkan. */
int medium_gpu(char *out, size_t size) {
    int found = 0;
    out[0] = 0;
    VkApplicationInfo app = { VK_STRUCTURE_TYPE_APPLICATION_INFO };
    app.apiVersion = VK_API_VERSION_1_3;  /* what every DXVK we ship asks for */
    VkInstanceCreateInfo make = { VK_STRUCTURE_TYPE_INSTANCE_CREATE_INFO };
    make.pApplicationInfo = &app;
    VkInstance instance;
    if (vkCreateInstance(&make, NULL, &instance) != VK_SUCCESS) return 0;

    /* A phone has one graphics chip; the first one is the one games get. VK_INCOMPLETE only says that there are more. */
    uint32_t one = 1;
    VkPhysicalDevice chip;
    VkResult r = vkEnumeratePhysicalDevices(instance, &one, &chip);
    if ((r != VK_SUCCESS && r != VK_INCOMPLETE) || !one) goto done;

    VkPhysicalDeviceProperties p;
    vkGetPhysicalDeviceProperties(chip, &p);
    say(out, size, "api %u.%u.%u\n", VK_API_VERSION_MAJOR(p.apiVersion), VK_API_VERSION_MINOR(p.apiVersion), VK_API_VERSION_PATCH(p.apiVersion));
    say(out, size, "push %u\n", p.limits.maxPushConstantsSize);
    found = 1;
    /* Older than 1.3: no DXVK of ours runs, and the structures for 1.3 below must not be asked for. */
    if (p.apiVersion < VK_API_VERSION_1_3) goto done;

    uint32_t count = 0;
    vkEnumerateDeviceExtensionProperties(chip, NULL, &count, NULL);
    VkExtensionProperties *ext = calloc(count ? count : 1, sizeof *ext);
    if (!ext) { found = 0; goto done; }
    r = vkEnumerateDeviceExtensionProperties(chip, NULL, &count, ext);
    if (r != VK_SUCCESS && r != VK_INCOMPLETE) { free(ext); found = 0; goto done; }

    /* The chain of questions. A structure of an extension may only be in it when the driver knows that extension. */
    VkPhysicalDeviceVulkan13Features f13 = { VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_VULKAN_1_3_FEATURES };
    VkPhysicalDeviceVulkan12Features f12 = { VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_VULKAN_1_2_FEATURES, &f13 };
    VkPhysicalDeviceVulkan11Features f11 = { VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_VULKAN_1_1_FEATURES, &f12 };
    VkPhysicalDeviceFeatures2 f = { VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_FEATURES_2, &f11 };
    VkPhysicalDeviceRobustness2FeaturesEXT robust = { VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_ROBUSTNESS_2_FEATURES_EXT };
    VkPhysicalDeviceTransformFeedbackFeaturesEXT xfb = { VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_TRANSFORM_FEEDBACK_FEATURES_EXT };
    VkPhysicalDeviceDepthClipEnableFeaturesEXT clip = { VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_DEPTH_CLIP_ENABLE_FEATURES_EXT };
    VkPhysicalDeviceMaintenance5FeaturesKHR m5 = { VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_MAINTENANCE_5_FEATURES_KHR };
    VkPhysicalDeviceMaintenance6FeaturesKHR m6 = { VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_MAINTENANCE_6_FEATURES_KHR };
#define CHAIN(s, name) if (has(ext, count, name)) { (s).pNext = f.pNext; f.pNext = &(s); }
    CHAIN(robust, VK_EXT_ROBUSTNESS_2_EXTENSION_NAME)
    CHAIN(xfb, VK_EXT_TRANSFORM_FEEDBACK_EXTENSION_NAME)
    CHAIN(clip, VK_EXT_DEPTH_CLIP_ENABLE_EXTENSION_NAME)
    CHAIN(m5, VK_KHR_MAINTENANCE_5_EXTENSION_NAME)
    CHAIN(m6, VK_KHR_MAINTENANCE_6_EXTENSION_NAME)
    vkGetPhysicalDeviceFeatures2(chip, &f);

#define TELL(s, name) if ((s).name) say(out, size, "has " #name "\n");
#define CORE(name) TELL(f.features, name)
    CORE(depthBiasClamp) CORE(depthClamp) CORE(dualSrcBlend) CORE(fillModeNonSolid) CORE(fragmentStoresAndAtomics) CORE(fullDrawIndexUint32)
    CORE(geometryShader) CORE(imageCubeArray) CORE(independentBlend) CORE(multiDrawIndirect) CORE(multiViewport) CORE(occlusionQueryPrecise)
    CORE(robustBufferAccess) CORE(sampleRateShading) CORE(samplerAnisotropy) CORE(shaderClipDistance) CORE(shaderCullDistance)
    CORE(shaderImageGatherExtended) CORE(shaderInt16) CORE(shaderInt64) CORE(shaderSampledImageArrayDynamicIndexing) CORE(textureCompressionBC)
    TELL(f11, shaderDrawParameters) TELL(f11, storageBuffer16BitAccess)
    TELL(f12, bufferDeviceAddress) TELL(f12, descriptorIndexing) TELL(f12, storageBuffer8BitAccess) TELL(f12, descriptorBindingSampledImageUpdateAfterBind)
    TELL(f12, descriptorBindingUpdateUnusedWhilePending) TELL(f12, descriptorBindingPartiallyBound) TELL(f12, hostQueryReset) TELL(f12, runtimeDescriptorArray)
    TELL(f12, samplerMirrorClampToEdge) TELL(f12, scalarBlockLayout) TELL(f12, shaderInt8) TELL(f12, timelineSemaphore)
    TELL(f12, uniformBufferStandardLayout) TELL(f12, vulkanMemoryModel)
    TELL(f13, inlineUniformBlock) TELL(f13, computeFullSubgroups) TELL(f13, dynamicRendering) TELL(f13, maintenance4) TELL(f13, shaderDemoteToHelperInvocation)
    TELL(f13, shaderZeroInitializeWorkgroupMemory) TELL(f13, subgroupSizeControl) TELL(f13, synchronization2)
    TELL(robust, robustBufferAccess2) TELL(robust, nullDescriptor) TELL(xfb, transformFeedback) TELL(xfb, geometryStreams) TELL(clip, depthClipEnable)
    TELL(m5, maintenance5) TELL(m6, maintenance6)
    /* Extensions without a switch of their own. DXVK 3 wants the KHR one; the older EXT one, which the Adreno 810 has, does not count for it.
     * Its name is written out because older Vulkan headers do not know it. */
    if (has(ext, count, "VK_KHR_load_store_op_none")) say(out, size, "has khrLoadStoreOpNone\n");
    if (has(ext, count, VK_KHR_SWAPCHAIN_EXTENSION_NAME)) say(out, size, "has khrSwapchain\n");
    free(ext);
done:
    vkDestroyInstance(instance, NULL);
    return found;
}

#ifdef __ANDROID__
#include <jni.h>
/* app.medium.companion.Graphics.ask(): the text above, or null. */
JNIEXPORT jstring JNICALL Java_app_medium_companion_Graphics_ask(JNIEnv *env, jobject self) {
    char out[4096];
    (void)self;
    return medium_gpu(out, sizeof out) ? (*env)->NewStringUTF(env, out) : NULL;
}
#else
/* On a computer, to try it: cc android/gpu/gpu.c -lvulkan */
int main(void) { char out[4096]; int ok = medium_gpu(out, sizeof out); fputs(out, stdout); return !ok; }
#endif
