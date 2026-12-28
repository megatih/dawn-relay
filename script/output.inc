        [cb waitUntilCompleted];
        static FILE *video,*audio;
        if (!video && getenv("RELAY_MOVIE")) {
            video=fopen("frames.bgra","wb");
            audio=fopen("mix.f32","wb");
            if (!video || !audio) abort();
        }
        if (video) {
            for (int row=0;row<h;row++) fwrite((char*)capture.contents+row*stride,4,w,video);
            struct { UInt32 n; AudioBuffer buffers[2]; } bus={0};
            float l[735],r[735];
            Stereo samples[735];
            bus.n=2;
            bus.buffers[0].mData=l;
            bus.buffers[1].mData=r;
            BOOL silent;
            mixEffects(&silent,NULL,735,(AudioBufferList *)&bus);
            for(int j=0;j<735;j++) samples[j]=(Stereo){l[j],r[j]};
            fwrite(samples,sizeof(Stereo),735,audio);
        } else {
            CGColorSpaceRef cs=CGColorSpaceCreateDeviceRGB();
            CGContextRef ctx=CGBitmapContextCreate(capture.contents,w,h,8,stride,cs,kCGImageAlphaNoneSkipFirst|kCGBitmapByteOrder32Little);
            CGImageRef img=CGBitmapContextCreateImage(ctx);
            NSBitmapImageRep *b=[[NSBitmapImageRep alloc] initWithCGImage:img];
            [[b representationUsingType:NSBitmapImageFileTypePNG properties:@{}] writeToFile:[NSString stringWithFormat:@"shot%02llu.png",frameID] atomically:YES];
            CGImageRelease(img);
            CGContextRelease(ctx);
            CGColorSpaceRelease(cs);
        }
