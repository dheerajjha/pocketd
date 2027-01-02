#include "ImageDecoder.h"
#include <CoreGraphics/CoreGraphics.h>
#include <ImageIO/ImageIO.h>
#include <limits.h>
#include <stdint.h>
#include <stdlib.h>

// The pinned LocalLLMClientLlama implements these callbacks in Swift. Its partial
// link makes both symbols local in Release, leaving the separate mtmd helper
// unable to resolve them. Weak definitions let the package's exports win whenever
// they exist (including Debug). No dependency edits or linker search paths.
__attribute__((weak))
const unsigned char *stbi_load_from_memory(const void *buffer, size_t size,
        int *width, int *height, int *channels, int requestedChannels) {
    if (!buffer || !size || size > LONG_MAX || !width || !height || requestedChannels != 3) return NULL;
    CFDataRef data = CFDataCreateWithBytesNoCopy(NULL, buffer, (CFIndex)size, kCFAllocatorNull);
    if (!data) return NULL;
    CGImageSourceRef source = CGImageSourceCreateWithData(data, NULL);
    CFRelease(data);
    if (!source) return NULL;
    CGImageRef image = CGImageSourceCreateImageAtIndex(source, 0, NULL);
    CFRelease(source);
    if (!image) return NULL;

    size_t w = CGImageGetWidth(image), h = CGImageGetHeight(image);
    // The composer sends at most 896 pixels per side. Leave room for larger
    // inputs without allowing an unbounded second raster or a size overflow.
    if (w == 0 || h == 0 || w > INT_MAX || h > INT_MAX || w > (16 * 1024 * 1024) / h) {
        CGImageRelease(image);
        return NULL;
    }
    unsigned char *pixels = malloc(w * h * 4);
    CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceDisplayP3);
    CGContextRef context = pixels && space ? CGBitmapContextCreate(pixels, w, h, 8, w * 4, space,
        kCGBitmapByteOrder32Big | kCGImageAlphaNoneSkipLast) : NULL;
    if (space) CGColorSpaceRelease(space);
    if (!context) {
        CGImageRelease(image);
        free(pixels);
        return NULL;
    }
    CGRect bounds = CGRectMake(0, 0, w, h);
    CGContextSetRGBFillColor(context, 1, 1, 1, 1);
    CGContextFillRect(context, bounds);
    CGContextDrawImage(context, bounds, image);
    CGContextRelease(context);
    CGImageRelease(image);

    // Core Graphics draws RGBX. mtmd consumes tightly packed RGB triplets.
    for (size_t i = 0; i < w * h; ++i) {
        pixels[3 * i] = pixels[4 * i];
        pixels[3 * i + 1] = pixels[4 * i + 1];
        pixels[3 * i + 2] = pixels[4 * i + 2];
    }
    *width = (int)w;
    *height = (int)h;
    if (channels) *channels = 3;
    return pixels;
}

__attribute__((weak))
void stbi_image_free(const unsigned char *pixels) { free((void *)pixels); }
