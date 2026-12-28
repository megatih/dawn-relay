        int w=(int)drawable.texture.width, h=(int)drawable.texture.height;
        int stride=(w*4+255)&~255;
        id<MTLBuffer> capture=[gpu newBufferWithLength:stride*h options:MTLResourceStorageModeShared];
        id<MTLBlitCommandEncoder> blit=[cb blitCommandEncoder];
        [blit copyFromTexture:drawable.texture sourceSlice:0 sourceLevel:0 sourceOrigin:MTLOriginMake(0,0,0)
            sourceSize:MTLSizeMake(w,h,1) toBuffer:capture destinationOffset:0 destinationBytesPerRow:stride destinationBytesPerImage:stride*h];
        [blit endEncoding];
