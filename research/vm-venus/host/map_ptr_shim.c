// libkrun 1.19.8 on macOS calls virgl_renderer_resource_get_map_ptr(), which only existed in slp's
// 0.10.4-krunkit fork of virglrenderer (it returned a host pointer stored on the resource).
// Upstream virglrenderer keeps macOS Venus blobs as SHM fds instead; virgl_renderer_resource_map()
// mmaps that fd and returns the pointer, so this adapter maps once and hands the pointer back.
#include <stdint.h>
#include <stddef.h>

int virgl_renderer_resource_map(uint32_t res_handle, void **map, uint64_t *out_size);

int virgl_renderer_resource_get_map_ptr(uint32_t res_handle, uint64_t *map_ptr)
{
   void *map = NULL;
   uint64_t size = 0;
   int ret = virgl_renderer_resource_map(res_handle, &map, &size);
   if (ret == 0)
      *map_ptr = (uint64_t)(uintptr_t)map;
   return ret;
}
