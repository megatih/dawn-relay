#!/bin/bash
# Build and run a separate inspection executable. Never reuse a previous run.
set -euo pipefail
cd "$(dirname "$0")/.."
mode="${1:-still}"
case "$mode" in
    still|fall|flow|tutorial|tutorialclip|walk|live|review|clip|movie|tour|bench|worldbench|arrivalbench) ;;
    *) echo "Unknown study mode. See docs/testing.md." >&2; exit 2 ;;
esac
if [[ $# -gt 2 || "${2:---build-only}" != --build-only ]]; then
    echo "usage: $0 MODE [--build-only]" >&2
    exit 2
fi
if [[ "$mode" == live && $# -lt 2 ]]; then
    if [[ ! -f "${RELAY_REPLAY:-}/level-1/progress.json" ]]; then
        echo 'Set RELAY_REPLAY to the checkpoint directory produced by walk.' >&2
        exit 2
    fi
    export RELAY_REPLAY="$(cd "$RELAY_REPLAY" && pwd)"
fi
mkdir -p build/anatomy
out=$(mktemp -d "$PWD/build/anatomy/$mode.XXXXXX")
echo "Inspection directory: $out"
cp -R game ui renderer native assets shaders package.blood "$out/"
sed '/^pub fn main()/,$d' main.blood > "$out/main.blood"
host="$out/native/host.m"
if [[ "$mode" == bench || "$mode" == worldbench || "$mode" == arrivalbench ]]; then
    # Use the original benchmark choreography at the same resolutions.
    if [[ "$mode" == arrivalbench ]]; then
        sed '/^pub fn main()/,$d' script/flow.blood.in >> "$out/main.blood"
        cat script/arrivalbench.blood.in >> "$out/main.blood"
    elif [[ "$mode" == worldbench ]]; then
        sed '/^pub fn main()/,$d' script/flow.blood.in >> "$out/main.blood"
        cat script/worldbench.blood.in >> "$out/main.blood"
    else
        cat script/stress.blood.in >> "$out/main.blood"
    fi
    sed -i '' -e '/static uint64_t frameID;/a\
static FILE *stats; static double startTime;
' -e '/if (!mixer) setupMixer();/a\
        if (!stats) { stats=fopen("profile.csv","w"); fprintf(stats,"frame,width,height,sceneWidth,solids,effects,elapsed,gpu,present\\n"); fprintf(stderr,"%s\\n",gpu.name.UTF8String); }
' -e '/\*out = keys;/i\
        if (frameID==1680) [NSThread sleepForTimeInterval:0.045];\
        startTime = CACurrentMediaTime();
' -e '/Keep the resolve/i\
        pixels = frameID<480 ? CGSizeMake(2880,1620) : CGSizeMake(3840,2160);
' -e '/\[cb presentDrawable:drawable\];/i\
        NSUInteger w=drawable.texture.width,h=drawable.texture.height,sw=sceneColor.width; uint64_t n=frameID; double cpu=1000*(CACurrentMediaTime()-startTime);\
        [drawable addPresentedHandler:^(id<MTLDrawable> d){ fprintf(stats,"%llu,%lu,%lu,%lu,%zu,%zu,%.3f,%.3f,%.7f\\n",n,w,h,sw,count,effectCount,cpu,1000*(cb.GPUEndTime-cb.GPUStartTime),d.presentedTime); }];
' "$host"
else
    if [[ "$mode" == fall ]]; then
        echo 'priv const FALL: bool = true' >> "$out/main.blood"
    else
        echo 'priv const FALL: bool = false' >> "$out/main.blood"
    fi
    if [[ "$mode" == movie || "$mode" == tour || "$mode" == clip || "$mode" == tutorialclip ]]; then
        echo 'priv const MOVIE: bool = true' >> "$out/main.blood"
        export RELAY_MOVIE=1
    else
        echo 'priv const MOVIE: bool = false' >> "$out/main.blood"
        unset RELAY_MOVIE
    fi
    case "$mode" in
        walk|live|review|clip|tutorial|tutorialclip)
            sed '/^pub fn main()/,$d' script/flow.blood.in >> "$out/main.blood"
            cat script/player.blood.in >> "$out/main.blood"
            if [[ "$mode" == walk || "$mode" == live ]]; then
                sed -n '/^priv fn steer_clear/,/^test "/{ /^test "/!p; }' game/campaign/campaign_tests.blood >> "$out/main.blood"
                sed -n '/^priv fn frontier_pilot/,/^}/p' game/campaign/frontier_tests.blood >> "$out/main.blood"
                cat "script/$mode.blood.in" >> "$out/main.blood"
            else
                if [[ "$mode" == tutorial || "$mode" == tutorialclip ]]; then
                    cat script/tutorial.blood.in >> "$out/main.blood"
                else
                    cat script/review.blood.in >> "$out/main.blood"
                fi
            fi
            ;;
        flow|tour) cat script/flow.blood.in >> "$out/main.blood" ;;
        *) cat script/study.blood.in >> "$out/main.blood" ;;
    esac
    if [[ "$mode" != live ]]; then
        sed -i '' -e 's/view.paused = YES;/view.paused = YES; view.framebufferOnly = NO;/' \
            -e 's/if (!mixer) setupMixer();/if (!frameID) [window setContentSize:NSMakeSize(1440,810)];/' \
            -e 's/NSSize size = view.bounds.size;/NSSize size = NSMakeSize(1440,810);/' \
            -e 's/double scale = MIN(window.backingScaleFactor, MIN(3840\/size.width,2160\/size.height));/double scale = 1;/' \
            -e '/\[cb presentDrawable:drawable\];/r script/capture.inc' \
            -e '/\[cb commit\];/r script/output.inc' "$host"
    fi
fi
cd "$out"
blood build --release -o inspection
if [[ $# -lt 2 ]]; then
    unset RELAY_AUDIT
    exec ./inspection
fi
