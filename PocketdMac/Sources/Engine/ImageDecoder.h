#ifndef POCKETD_MAC_IMAGE_DECODER_H
#define POCKETD_MAC_IMAGE_DECODER_H
#include <stddef.h>

// The Darwin signatures in LocalLLMClientLlamaC/stb/stb_image.h use size_t.
const unsigned char *stbi_load_from_memory(const void *buffer, size_t size,
        int *width, int *height, int *channels, int requestedChannels);
void stbi_image_free(const unsigned char *pixels);
#endif
