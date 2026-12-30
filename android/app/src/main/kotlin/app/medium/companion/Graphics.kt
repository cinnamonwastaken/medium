package app.medium.companion

import android.content.Context
import android.os.Build
import java.io.File

/**
 * The DXVK versions inside the engine (ci/build-android-engine.sh) and what each insists on in a graphics driver, in DXVK's own words.
 * Taken from the sources of exactly these versions: **read the lists again when a version changes.**
 */
enum class Dxvk(val version: String, val folder: String, val needs: Set<String>) {
    /** The normal one. What `patches/dxvk/0001` made optional for Mali chips is not in the list. */
    New("3.2.1", "dxvk", parts("""
        depthBiasClamp depthClamp dualSrcBlend fragmentStoresAndAtomics fullDrawIndexUint32 geometryShader imageCubeArray independentBlend occlusionQueryPrecise
        robustBufferAccess sampleRateShading samplerAnisotropy shaderImageGatherExtended shaderInt16 shaderInt64 shaderSampledImageArrayDynamicIndexing
        shaderDrawParameters storageBuffer16BitAccess bufferDeviceAddress descriptorIndexing storageBuffer8BitAccess descriptorBindingSampledImageUpdateAfterBind
        descriptorBindingUpdateUnusedWhilePending descriptorBindingPartiallyBound hostQueryReset runtimeDescriptorArray samplerMirrorClampToEdge scalarBlockLayout
        shaderInt8 timelineSemaphore uniformBufferStandardLayout vulkanMemoryModel inlineUniformBlock computeFullSubgroups dynamicRendering maintenance4
        shaderDemoteToHelperInvocation shaderZeroInitializeWorkgroupMemory subgroupSizeControl synchronization2 depthClipEnable nullDescriptor
        khrLoadStoreOpNone maintenance5 maintenance6 khrSwapchain""")),
    /** For drivers without maintenance5 and 6, first seen on an Adreno 810 (driver 800.77). 2.7 already insists on maintenance5. */
    Old("2.6.2", "dxvk-2.6.2", parts("""
        depthBiasClamp depthClamp dualSrcBlend fillModeNonSolid fullDrawIndexUint32 geometryShader imageCubeArray independentBlend multiDrawIndirect multiViewport
        occlusionQueryPrecise robustBufferAccess sampleRateShading shaderClipDistance shaderCullDistance shaderImageGatherExtended textureCompressionBC
        shaderDrawParameters hostQueryReset samplerMirrorClampToEdge timelineSemaphore vulkanMemoryModel dynamicRendering maintenance4 shaderDemoteToHelperInvocation
        synchronization2 robustBufferAccess2 nullDescriptor transformFeedback geometryStreams khrSwapchain"""));

    companion object {
        /** The files the two versions swap. The others in `dxvk` (DirectX 12, OpenGL, controllers) exist only once. */
        val files = listOf("d3d8.dll", "d3d9.dll", "d3d10core.dll", "d3d11.dll", "dxgi.dll")
    }
}
private fun parts(s: String) = s.trim().split(Regex("\\s+")).toSet()

/** What the graphics driver can do, and what follows from it for a game. */
object Graphics {
    /** android/gpu/gpu.c: one thing per line, or null without Vulkan. */
    private external fun ask(): String?

    /** What the driver has. Null: nobody knows, because the library is missing or the driver gave no answer. */
    val has: Set<String>? by lazy { runCatching { System.loadLibrary("mediumgpu"); ask()?.let(::read) }.getOrNull() }
    internal fun read(answer: String): Set<String> = answer.lines().mapNotNull { l -> l.removePrefix("has ").takeIf { it != l } }.toSet()

    /** The DXVK for this phone. `forced`: a version's number, from the file `env` of a test copy, to try the other one. */
    fun pick(forced: String?): Dxvk = pick(has, forced)
    /**
     * The new one wherever it runs, so that nothing changes on phones that work today, and also when nothing is known. The old one only where it has all it needs.
     * When neither fits, the game starts all the same: one that draws with OpenGL or Vulkan needs no DXVK, and nobody can tell from outside.
     */
    internal fun pick(has: Set<String>?, forced: String?): Dxvk = Dxvk.entries.firstOrNull { it.version == forced }
        ?: if (has == null || has.containsAll(Dxvk.New.needs) || !has.containsAll(Dxvk.Old.needs)) Dxvk.New else Dxvk.Old

    /** The message of a start that failed because of the driver, with the one thing the player wants to know: that pressing Play again is no use. */
    fun told(missing: String) = missing + "\n" + t("Trying again won't help. An update of the phone or of Medium may.", "Nochmal versuchen hilft nicht. Ein Update des Handys oder von Medium vielleicht.")

    // Starts that cannot work are remembered: one file, one line per start. An update of the phone (its driver comes with it), of the engine or of Medium makes all of them void.

    private fun file(c: Context) = File(c.filesDir, "cannot")
    /** Medium's own number too: a new version may choose differently with the same engine, and the message promises that an update may help. */
    private fun stamp(c: Context) = Build.FINGERPRINT + " " + (Windows.packed(c) ?: "dev") + " " + c.packageManager.getPackageInfo(c.packageName, 0).longVersionCode
    /** Why this start failed last time, if nothing has changed since; null when it is worth trying. */
    fun known(c: Context, start: String): String? = runCatching { known(file(c).readText(), stamp(c), start) }.getOrNull()?.let { told(it) }
    /**
     * Only when DXVK itself refused the driver. Not for DirectX 12: many games go on with DirectX 11 when 12 is missing, and one that then ended
     * for another reason would never be allowed to start again.
     */
    fun remember(c: Context, start: String, missing: String) { runCatching {
        if (Windows.missing12(c) != null) return
        val f = file(c); f.writeText(noted(if (f.exists()) f.readText() else "", stamp(c), start, missing))
    } }

    /** The player wants to try all the same: this start counts as never tried. */
    fun forget(c: Context, start: String) { runCatching { file(c).let { f -> f.writeText(without(f.readText(), start)) } } }
    internal fun without(notes: String, start: String) = notes.lines().filterIndexed { i, l -> i == 0 || l.substringBefore(' ') != key(start) }.joinToString("\n")

    internal fun known(notes: String, stamp: String, start: String): String? {
        val l = notes.lines(); if (l.first() != stamp) return null
        return l.drop(1).firstOrNull { it.substringBefore(' ') == key(start) }?.substringAfter(' ')?.replace('\t', '\n')
    }
    internal fun noted(notes: String, stamp: String, start: String, missing: String): String {
        val old = notes.lines().let { l -> if (l.first() == stamp) l.drop(1).filter { it.isNotEmpty() && it.substringBefore(' ') != key(start) }.takeLast(49) else emptyList() }
        return (listOf(stamp) + old + (key(start) + " " + missing.replace('\n', '\t'))).joinToString("\n")
    }
    private fun key(start: String) = Integer.toHexString(start.lowercase().hashCode())
}
