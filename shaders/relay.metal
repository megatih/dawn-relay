#include <metal_stdlib>
using namespace metal;

struct Instance {
    packed_float3 center; uint kind;
    packed_float3 size; float yaw;
    float pitch, roll; uint color; float glow;
};
struct Camera {
    packed_float3 eye; float yaw;
    float pitch, lens, aspect, time;
    float region, width, height, shimmer;
};
struct Panel {
    float4 rect;
    uint color;
    float opacity, radius, angle, size;
    uint style, align, length;
};
struct World {
    float4 clip [[position]];
    float3 pos, local, light, smoothNormal;
    float2 uv;
    float4 paint;
    float depth;
    uint kind [[flat]];
    float fade [[flat]];
    uint finishID [[flat]];
    float3 rest;
};
struct Screen { float4 clip [[position]]; float2 uv; };
constant float3 sunDir = float3(-.64,.72,-.27);
constant float2 corners[6]={{0,0},{1,0},{1,1},{1,1},{0,1},{0,0}};
float3 rgb(uint c) { return float3((c>>16)&255,(c>>8)&255,c&255)/255.; }
float2 rotate2(float2 a,float t) {
    return float2(a.x*cos(t)-a.y*sin(t),a.x*sin(t)+a.y*cos(t));
}
float hash(float2 p) {
    float3 v=fract(float3(p.xyx)*float3(.1031,.103,.0973));
    v+=dot(v,v.yzx+33.33);
    return fract((v.x+v.y)*v.z);
}
float noise(float2 p) {
    float2 i=floor(p),f=fract(p);
    f=f*f*(3.-2.*f);
    return mix(mix(hash(i),hash(i+float2(1,0)),f.x),
               mix(hash(i+float2(0,1)),hash(i+1.),f.x),f.y);
}
float fbm(float2 p) {
    return .53*noise(p)+.27*noise(p*2.12+36.)+.14*noise(p*4.41)+.06*noise(p*9.32);
}
float3 haze(float region) {
    if(region==16 || region==18 || region==19) return float3(.38,.59,.73);
    if(region==17 || region==24) return float3(.94,.56,.39);
    if(region==20) return float3(.62,.36,.26);
    if(region==21) return float3(.12,.54,.57);
    if(region==22) return float3(.57,.47,.76);
    if(region==23 || region==25) return float3(.57,.24,.39);
    if(region==6 || region==12) return float3(.49,.64,.69);
    if(region==7 || region==9 || region==10) return float3(.93,.49,.26);
    if(region==11) return float3(.65,.86,.93);
    if(region==13 || region==14) return float3(.27,.39,.55);
    if(region==15) return float3(.65,.29,.27);
    return region==2 ? float3(1,.55,.32) : region==3 ? float3(.47,.73,.93) :
           region==4 ? float3(.42,.36,.57) : region==5 ? float3(.68,.24,.49) :
           float3(1,.78,.55);
}

float3 rotateBody(float3 q,Instance m) {
    q.yz=rotate2(q.yz,m.pitch);
    q.xy=rotate2(q.xy,m.roll);
    q.xz=rotate2(q.xz,m.yaw);
    return q;
}

float sunLevel(constant Camera &c) {
    return c.region!=0 || c.eye.z==6. ? 1. : smoothstep(-.91,.5,cos(c.time*.028));
}
float riverAxis(float x) {
    return -38.5+2.4*sin(.112*x)+.83*sin(.26*x+.71);
}
float channel(float z,float region) {
    if(region==6.) return 15.+1.68*sin(z*.132);
    if(region==12.) return 13.8;
    if(region==16.) return 19.2+2.1*sin(z*.097);
    return 14.8+sin(z*.26)+.5*cos(z*.104);
}
float breadth(float region) {
    return region==16. ? 10.8 : region==12. ? 4.6 : region==6. ? 6.4 : 5.45;
}
// Each tile shares its boundary vertices with its neighbors. The height field
// and rock texture are sampled in the same coordinates as the advancing road.
float3 point(uint id,Instance m) {
    uint j=id%9, k=id/9;
    float3 size=float3(m.size);
    float3 center=float3(m.center);
    float a=float(j%8)*M_PI_F*.25;
    float2 p=float2(cos(a),sin(a));
    if (m.kind==8) {
        float2 q=center.xz+(float2(j,k)-float2(4,2.5))*size.xz;
        float2 pos=q-float2(0,m.yaw);
        float clearance=m.pitch;
        float flank=smoothstep(clearance,clearance+22.,abs(q.x));
        float distant=m.roll==0 ? smoothstep(39.,70.,abs(q.y+5.)) : 1.-smoothstep(-114.,-99.,q.y);
        float ridge=1.-abs(2.*noise(pos*.047+noise(pos*.094)*.32)-1.);
        float detail=fbm(pos*.12+12.5);
        float height=(.08+.58*ridge+.65*detail)*(.26+.98*noise(pos*.024+15.));
        float elev=-.44+max(flank*12.,distant*19.)*height;
        if(m.roll==0) {
            float bank=abs(q.y-riverAxis(q.x));
            float floodplain=smoothstep(6.,22.,bank+1.8*detail);
            elev=mix(-1.55,mix(-.48,elev,floodplain)+.42*detail,smoothstep(3.55,6.15,bank));
            elev=mix(-.44,elev,smoothstep(0.,5.,max(abs(q.x)-30.,abs(q.y+4.)-26.)));
        } else if(m.roll==6 || m.roll==12 || m.roll==16 || m.roll==18) {
            float bank=abs(abs(q.x)-channel(pos.y,m.roll));
            elev=mix(-1.51,elev,smoothstep(breadth(m.roll)-.65,breadth(m.roll)+1.7,bank));
        }
        return float3(q.x,elev,q.y);
    }
    constexpr float yy[6]={-1,-1,-.81,.81,1,1};
    constexpr float xx[6]={0,.91,1,1,.91,0};
    float y=yy[k];
    float width=xx[k];
    if (m.kind==0 || m.kind==10 || m.kind==12 || m.kind==15 || m.kind==16) {
        constexpr float2 bevel[8]={{-.86,-1},{.86,-1},{1,-.86},{1,.86},{.86,1},{-.86,1},{-1,.86},{-1,-.86}};
        p=bevel[j%8];
        float border=min(size.y,min(size.x,size.z))*.09;
        float2 inset=k==1||k==4?border/size.xz:float2(0);
        p=sign(p)*(1.-(1.-abs(p))*min(size.x,size.z)/size.xz-inset);
        width=k==0||k==5?0.:1.;
        if(k==2 || k==3) y=sign(y)*(1.-border/size.y);
    } else if(m.kind==5) {
        constexpr float2 section[6]={{.93,-1},{1,-1},{1,1},{.93,1},{.93,-1},{.93,-1}};
        width=section[k].x;
        y=section[k].y;
    } else if(m.kind==14) {
        constexpr float profile[6]={0.,.79,1.,.86,.45,0.};
        width=profile[k];
        y=float(k)*.4-1.;
        p.y+=.18*y;
        p.x*=1.-.21*p.y;
        y-=p.y*.22;
    } else if(m.kind==9) {
        float latitude=(float(k)*.2-.5)*M_PI_F;
        y=sin(latitude);
        width=cos(latitude);
    } else if(m.kind==7 || m.kind==11 || m.kind==13) {
        // Silhouette noise depends only on local vertex and stable object seed.
        float r=hash(float2(j%8,k)+m.yaw*31.);
        y=float(k)*.4-1.;
        if(m.kind==7 || m.kind==13) {
            constexpr float profile[6]={0.,.96,1.,.83,.55,0.};
            float knot=hash(float2(j%8,3)+m.yaw*25.);
            width=profile[k]*(.86+.22*knot+.16*r);
            if(k>0 && k<5) y+=(r-.5)*.16;
            if(m.kind==13) {
                constexpr float strata[6]={0.,1.,.92,.83,.73,0.};
                width=strata[k]*(.87+.17*knot+.08*r);
                if(k==4) y=.95+.09*r;
            }
        } else {
            width=k==0?0.:pow(saturate(1.-(float(k)-1.)*.25),.85)*(.65+.52*r);
            if(k==1) y-=r*.38;
            p=rotate2(p,y*.37);
        }
    } else {
        if(m.kind==2) width*=.765-.235*y;
        if(m.kind==3) width*=.52-.48*y;
        if(m.kind==4) width*=.66+.10*y;
        if(m.kind==6) width*=.45-.33*y;
    }
    return center+rotateBody(float3(p.x*width,y,p.y*width)*size*.5,m);
}

float3 lightCoord(float3 p) {
    float3 light=normalize(sunDir);
    float3 u=normalize(cross(float3(0,1,0),light));
    float3 v=cross(light,u);
    p.z+=4.;
    return float3(dot(u,p)/31.,dot(v,p)/31.,.5-dot(light,p)/120.);
}
float4 projectPoint(float3 p,constant Camera &c) {
    float3 view=p-float3(c.eye);
    view.xz=rotate2(view.xz,c.yaw);
    view.yz=rotate2(view.yz,c.pitch);
    return float4(view.x*c.lens/c.aspect,view.y*c.lens,-view.z*1.0005-.1,-view.z);
}
struct MeshVertex { packed_float3 pos, normal; float2 uv; };
struct DrawArgs { uint indices; atomic_uint instances; uint start; int base; uint first; };
kernel void classify(device const Instance *items [[buffer(0)]], device DrawArgs *a [[buffer(1)]],
                     device uint *visible [[buffer(2)]],constant Camera &c [[buffer(3)]],constant uint &parts [[buffer(4)]],device const uint4 *meta [[buffer(5)]],uint i [[thread_position_in_grid]]) {
    Instance m=items[i];
    float3 p=m.center;
    float4 q=projectPoint(p,c);
    if(m.kind>16+parts) return;
    float3 size=abs(float3(m.size));
    float radius=m.kind==8 ? 32. : length(size)*.79;
    if(m.kind>=17) radius=as_type<float>(meta[m.kind-17].w)*max(max(size.x,size.y),size.z);
    if(m.kind==134) radius=96.;
    float projected=radius*c.lens/max(q.w,.1);
    bool rock=(m.kind>=116 && m.kind<=121) || (m.kind>=138 && m.kind<150);
    uint lod=rock ? (projected>.33 ? 0 : projected>.089 ? 1 : 2) : (projected>.18 ? 0 : projected>.049 ? 1 : 2);
    uint k=m.kind<17 ? 0 : m.kind-16+lod*parts;
    if (q.w+radius>0. && all(abs(q.xy)<q.w+radius*3.2)) {
        uint dst=atomic_fetch_add_explicit(&a[k].instances,1,memory_order_relaxed);
        visible[a[k].first+dst]=i;
    }
    if (m.kind!=134 && (m.color>>27)<13 && m.glow<.99 && abs(p.x)<35.+radius && abs(p.z+4.)<38.+radius) {
        uint dst=atomic_fetch_add_explicit(&a[k+3*parts+1].instances,1,memory_order_relaxed);
        visible[a[k+3*parts+1].first+dst]=i;
    }
}
float3 meshPoint(uint id,Instance m,device const MeshVertex *mesh,constant Camera &c) {
    if (m.kind<17) return point(id,m);
    float3 v=mesh[id].pos;
    if(m.kind==134) {
        float along=m.center.z+v.x*m.size.x;
        float s=along-m.yaw;
        float2 q=c.region==0 ? float2(v.x*m.size.x,riverAxis(v.x*m.size.x)+v.y*m.size.z) :
            float2(m.pitch*(channel(s,c.region)+v.y*m.size.z),along);
        float h=c.region==6. ? .117 : c.region==16. ? .093 : c.region==12. ? .011 : .026;
        float wave=h*(sin(s*1.37+v.y*7.-c.time*2.1)+.59*cos(s*.85+v.y*21.+c.time*1.53));
        return float3(q.x,m.center.y+wave,q.y);
    }
    if(m.kind>=122 && m.kind<=133) {
        float wind=c.time*1.49+m.center.x*.32+m.yaw;
        v.xz+=v.y*v.y*float2(.024*sin(wind)+.008*sin(wind*2.12+v.y*5.),.018*cos(wind*.64));
    } else if(m.kind==28) {
        float seed=m.yaw*5.1;
        float fringe=hash(round(v.xz*81.)+seed);
        v.y+=.29*v.z+fringe*.14;
        v.xz*=.64+.71*fringe;
    } else if(m.glow<0. && m.kind<63) {
        float layer=noise(float2(v.y*7.+m.yaw,v.z*3.));
        v.yz*=.8+.31*layer;
        v.x+=.21*(layer-.5)-v.y*.19;
    }
    return float3(m.center)+rotateBody(v*float3(m.size),m);
}
vertex float4 shadowVertex(uint id [[vertex_id]], uint i [[instance_id]], device const Instance *objects [[buffer(0)]],
    constant Camera &c [[buffer(1)]],device const MeshVertex *mesh [[buffer(3)]],device const uint *visible [[buffer(4)]]) {
    Instance m=objects[visible[i]];
    return float4(lightCoord(meshPoint(id,m,mesh,c)),1.);
}
struct Flash { float4 pos; float4 color; };
vertex World worldVertex(uint id [[vertex_id]],uint i [[instance_id]],
                         device const Instance *objects [[buffer(0)]],constant Camera &c [[buffer(1)]],
                         constant Flash *lights [[buffer(2)]],
                         device const MeshVertex *mesh [[buffer(3)]],device const uint *visible [[buffer(4)]]) {
    Instance m=objects[visible[i]];
    float3 p=meshPoint(id,m,mesh,c);
    World o;
    o.clip=projectPoint(p,c);
    // Refract distant geometry through the rising plume in front of it.
    // Test on the ray at the blast depth so foreground equipment stays sharp.
    float4 hot=lights[0].pos;
    if (hot.w>.15 && c.shimmer>0. && p.z<hot.z && hot.z<c.eye.z && m.glow<.9) {
        float2 ray=mix(float2(c.eye.xy),p.xy,(c.eye.z-hot.z)/(c.eye.z-p.z));
        float2 q=(ray-hot.xy-float2(0,1.2))*float2(.62,.37);
        float power=saturate(1.-dot(q,q)*.34)*saturate(hot.w*.32)*c.shimmer;
        float wave=sin(19.*q.y-13.*c.time+sin(q.x*7.+c.time*4.));
        o.clip.xy+=o.clip.w*power*float2(.004*wave/c.aspect,.0014*sin(15.*q.x+wave));
    }
    o.depth=o.clip.w;
    o.pos=p;
    o.light=lightCoord(p);
    o.paint=float4(rgb(m.color),m.glow);
    o.kind=m.kind;
    o.finishID=(m.color>>24)&7;
    o.fade=float(m.color>>27)/31.;
    o.rest=m.kind>=17 ? float3(mesh[id].pos) : float3(0.);
    o.smoothNormal=0.;
    o.uv=0.;
    if(m.kind>=17) {
        o.smoothNormal=normalize(rotateBody(float3(mesh[id].normal)/max(float3(m.size),.0001),m));
        o.uv=mesh[id].uv;
    }
    o.local=p-float3(m.center);
    if(m.kind==8) o.local=p-float3(0,0,m.yaw);
    if(m.kind==134) o.local=p-float3(0,0,m.yaw);
    if(m.kind==9) o.local/=float3(m.size)*float3(m.size);
    return o;
}

float3 stone(float3 color,float3 p,float3 normal,float region) {
    float2 uv=float2(p.x+p.y*.37,p.z+p.y*.68);
    float grain=fbm(uv*4.42+float2(.82,-.39)*p.y);
    float variation=noise(p.xz*.87);
    float layer=noise(float2(uv.x*.3,p.y*5.+variation+grain*2.));
    float3 rock=color*(.54+grain*.66+.36*layer+.16*variation);
    if(region==2.) {
        float height=p.y+.08*p.x+.042*p.z+grain*.1;
        float band=noise(float2(.19,height*3.72));
        float strata=smoothstep(.1,.25,band);
        rock*=mix(float3(.56,.37,.38),float3(.98,.89,.78),strata)*(.69+.47*band);
        rock+=float3(.18,.092,.058)*smoothstep(.35,.62,grain);
    }
    float flat=smoothstep(.46,.98,normal.y+grain*.32-.12);
    float moss=smoothstep(.21,.82,variation*1.12+grain*.33);
    if(region<1.5) {
        float3 cover=mix(float3(.44,.38,.27),float3(.21,.35,.24),moss);
        float pebble=noise(uv*43.);
        float grass=noise(uv*float2(82.,25.)+grain*4.);
        float wet=region==0 ? 1.-smoothstep(4.3,5.64,abs(p.z-riverAxis(p.x))+.41*grass) : 0.;
        cover*=.49+.82*grain+.25*grass;
        rock=mix(rock,cover,flat*.88*(1.-wet));
        rock*=.78+.45*pebble;
        rock*=1.-wet*.41;
    }
    if(region==3 || region<1.5) {
        float snow=smoothstep(7.,10.,p.y+grain*3.+variation*2.+(region==3?4.:0.));
        rock=mix(rock,float3(.81,.89,.97),snow*flat);
    }
    return rock;
}

// Store linear camera distance with the opaque HDR colour. No sampling an
// attachment while it is being written and no readback from Metal.
kernel void riverResolve(texture2d<half,access::read> scene [[texture(0)]],
                         depth2d<float,access::read> z [[texture(1)]],
                         texture2d<half,access::write> dst [[texture(2)]],
                         uint2 p [[thread_position_in_grid]]) {
    uint2 q=p*2;
    half3 rgb0=(scene.read(q).rgb+scene.read(q+uint2(1,0)).rgb+
                scene.read(q+uint2(0,1)).rgb+scene.read(q+uint2(1,1)).rgb)*.25h;
    float d=.1f/(1.0005f-z.read(q));
    dst.write(half4(rgb0,half(d)),p);
}

float2 screenPoint(float3 p,constant Camera &c) {
    float4 clip=projectPoint(p,c);
    return .5+clip.xy*float2(.5,-.5)/max(.01f,clip.w);
}

fragment float4 riverFragment(World in [[stage_in]],constant Camera &c [[buffer(1)]],
    texture2d<half> scene [[texture(0)]], texture2d_array<float> atlas [[texture(1)]],
    depth2d<float> shade [[texture(2)]],constant uint &steps [[buffer(3)]]) {
    constexpr sampler s(address::clamp_to_edge,filter::linear);
    constexpr sampler field(s_address::repeat,t_address::clamp_to_edge,filter::linear);
    constexpr sampler shadow(coord::normalized,address::clamp_to_edge,filter::linear,compare_func::less_equal);
    bool basin=c.region==0.;
    uint layer=basin ? 0 : c.region==6. ? 1 : c.region==12. ? 2 : c.region==16. ? 3 : 4;
    float period=basin ? 150. : layer==1 ? 47.59989 : layer==2 ? 84. : layer==3 ? 64.7751 : 120.83049;
    float2 uv=basin ? in.pos.xz : in.local.zx;
    float2 bank=float2(uv.x,basin ? uv.y+38.5 : abs(uv.y)-(layer==1?15.:layer==2?13.8:layer==3?19.2:14.8));
    float4 flow=atlas.sample(field,.5+bank/float2(period,28.),layer);
    float2 axis=normalize(float2(1.,(flow.g-.5)*2.22));
    float2 across=float2(-axis.y,axis.x);
    float clock=c.time*(layer==2?.24:layer==3?1.45:layer==1?1.14:.76);
    // Advect two offset patches and cross-fade at their reset boundaries.
    float phase=fract(clock*.27),b=fract(phase+.5);
    float2 drift=axis*flow.r*3.1;
    float2 a=bank-drift*phase;
    float2 q=bank-drift*b+13.48;
    float2 n=mix(float2(noise(a*float2(1.7,3.4)),noise(a*float2(3.2,6.7))),
                 float2(noise(q*float2(1.7,3.4)),noise(q*float2(3.2,6.7))),abs(phase*2.-1.))-.5;
    float angle=dot(bank,float2(1.7,3.6))-clock*2.9;
    n+=.18*cos(angle+1.1*n.y)*across+.10*sin(bank.x*4.6+bank.y+clock)*axis;
    float rain=0.;
    if(layer==3 || layer==1) {
        float2 t=bank*3.3;
        float age=fract(clock*1.85+hash(floor(t)));
        float r=length(fract(t)-.5);
        rain=(1.-age)*exp(-abs(r-.47*age)*43.);
        n+=rain*normalize(fract(t)-.5+.0001);
    }
    n+=.087*sin(bank.x*11.+bank.y*33.-clock*7.+n.x*6.)*across;
    n*=layer==1?.56:layer==3?.43:layer==2?.089:.16;
    float3 normal=normalize(float3(basin?n.x:n.y*sign(uv.y),1.,basin?n.y:n.x));
    float3 view=normalize(float3(c.eye)-in.pos);
    float3 ray=reflect(-view,normal);
    float fresnel=.034+.92*pow(1.-saturate(dot(normal,view)),4.2);
    float2 screen=screenPoint(in.pos,c);
    float4 bottom=float4(scene.sample(s,screen));
    float depth=clamp(bottom.a-in.depth,0.,8.);
    float2 warp=normal.xz*min(.026,depth*.017);
    float4 bend=float4(scene.sample(s,screen+warp));
    if(bend.a>in.depth+.06) bottom=bend;
    float3 clear=basin?float3(.044,.198,.165):layer==1?float3(.031,.179,.20):
                 layer==2?float3(.016,.062,.092):layer==3?float3(.044,.103,.154):float3(.037,.111,.127);
    float3 pass=exp(-depth*float3(1.05,.43,.33)*(basin?.92:1.97));
    float day=sunLevel(c);
    float3 skyColor=mix(haze(c.region),float3(.17,.36,.63),saturate(ray.y*1.76))*(.16+.84*day);
    float3 reflection=skyColor;
    if(ray.y>.015 && fresnel>.05) {
        float stride=.43;
        for(uint j=0;j<steps;j++) {
            float4 clip=projectPoint(in.pos+ray*stride,c);
            float2 st=.5+clip.xy*float2(.5,-.5)/max(.001f,clip.w);
            if(clip.w<.05 || any(st<.001) || any(st>.999)) break;
            float4 sampleCol=float4(scene.sample(s,st));
            float gap=clip.w-sampleCol.a;
            if(gap>0. && gap<.31+stride*.21) {
                float2 fade=smoothstep(.0,.094,min(st,1.-st));
                reflection=mix(reflection,sampleCol.rgb,fade.x*fade.y);
                break;
            }
            stride=stride*1.57+.19;
        }
    }
    float2 sh=in.light.xy*float2(.5,-.5)+.5;
    float sun=shade.sample_compare(shadow,sh,in.light.z-.00065);
    float3 bed=mix(clear*(.14+.86*day),bottom.rgb,pass);
    float micro=noise(bank*float2(6.,16.)-clock*axis*3.4);
    bed+=day*(micro-.5)*.037*max(flow.r,.32);
    float eddy=pow(saturate(1.-abs(n.y*12.+micro*.45)),7.);
    bed+=float3(.09,.126,.115)*eddy*sun*day*flow.a;
    float caustic=pow(saturate(1.-abs(noise(bank*2.+clock*.43)-noise(bank*2.3-clock*.28))*4.),5.);
    bed+=caustic*sun*pass*.067*day;
    float edge=(1.-smoothstep(.0,.19,flow.b))*smoothstep(.004,.068,flow.b);
    float pier=basin ? exp(-abs(bank.x-.34)*.96)*smoothstep(1.8,4.2,abs(bank.y)) : 0.;
    float turbulence=edge+.98*flow.a+pier+.7*(1.-smoothstep(.04,.32,depth));
    if(layer==1) turbulence+=.53*smoothstep(.62,.98,sin(angle)+n.x);
    if(layer==4) turbulence+=.43*exp(-abs(abs(bank.y)-2.0-.45*sin(bank.x*1.9-clock))*.9);
    float froth=smoothstep(.38,.88,noise(bank*7.-clock*axis+n*5.)+.21*n.x);
    float foam=saturate(turbulence*froth+.27*rain);
    float3 color=mix(bed,reflection,fresnel);
    color=mix(color,float3(.67,.82,.81)*(.38+.55*sun),foam*day);
    color+=sun*day*pow(saturate(dot(ray,normalize(sunDir))),280.)*float3(2.7,2.42,1.92);
    return float4(mix(color,skyColor,smoothstep(28.,98.,in.depth)*.65),1.);
}

fragment float4 worldFragment(World in [[stage_in]],constant Camera &c [[buffer(1)]],
                              depth2d<float> depthMap [[texture(0)]], texture2d_array<float> tiles [[texture(1)]], constant Flash *lights [[buffer(2)]]) {
    float3 eye=normalize(float3(c.eye)-in.pos);
    float3 normal=normalize(cross(dfdx(in.pos),dfdy(in.pos)));
    normal*=sign(dot(normal,eye));
    if(in.kind>=17) normal=normalize(in.smoothNormal);
    if(in.kind==9) normal=normalize(in.local);
    if(in.kind>=41) normal*=dot(normal,eye)<0. ? -1. : 1.;
    float3 sun=normalize(sunDir);
    float diffuse=saturate(dot(normal,sun));
    float2 st=in.light.xy*float2(.5,-.5)+.5;
    constexpr sampler sampleShadow(coord::normalized,address::clamp_to_edge,filter::linear,compare_func::less_equal);
    float visibility=0.;
    for(int j=0;j<4;j++) {
        float2 offset=(float2(j%2,j/2)-.5)*.00076;
        visibility+=.25*depthMap.sample_compare(sampleShadow,st+offset,in.light.z-.00053);
    }
    visibility=mix(visibility,1.,smoothstep(.43,.49,max(abs(st.x-.5),abs(st.y-.5))));
    float3 ambient=mix(float3(.22,.23,.34),float3(.65,.77,.97),normal.y*.5+.5);
    float3 key=c.region>=4?float3(.65,.45,.88):float3(.86,.66,.43);
    if(c.region>=6.) key=mix(float3(.55,.74,.87),haze(c.region),.6);
    float3 albedo=in.paint.rgb;
    float gloss=.09;
    float3 emissive=0.;
    float day=sunLevel(c);
    if(in.kind==63 || (in.kind>=116 && in.kind<=121) || (in.kind>=138 && in.kind<150)) {
        float3 p=in.local;
        float3 w=pow(abs(normal),float3(4.));
        w/=max(dot(w,float3(1.)),.001f);
        constexpr sampler tex(address::repeat,filter::linear,mip_filter::linear);
        float4 grain=tiles.sample(tex,p.yz*1.55,4)*w.x+tiles.sample(tex,p.xz*1.55,4)*w.y+tiles.sample(tex,p.xy*1.55,4)*w.z;
        float geode=fbm(p.xz*1.17+p.y*float2(.37,.62));
        float tilt=p.y+.13*p.x+.047*p.z+.145*geode;
        float s=noise(float2(tilt*4.,p.x*.24+geode));
        float seam=1.-smoothstep(.005,.047,abs(noise(p.xy*.64+p.z*.39+geode*.2)-.47));
        float wet=(c.region==0 || c.region==6 || c.region==16 || c.region==18 || c.region==12)
                ? 1.-smoothstep(-.61,-.14,in.pos.y+geode*.17) : 0.;
        float2 strata=float2(p.x+normal.y*p.z*.12+p.z*abs(normal.x),tilt+p.z*abs(normal.y));
        strata=mix(p.xz,strata,smoothstep(.12,.37,length(normal.xz)));
        float grit=noise(strata*94.+geode*4.);
        float chip=fbm(strata*15.+geode*3.);
        float ribbon=abs(fract(tilt*3.7+chip*.29)-.5);
        float joint=(1.-smoothstep(.002,.041,ribbon))*smoothstep(.28,.68,chip);
        float3 mica=float3(.124,.109,.083)*smoothstep(.64,.81,geode);
        float3 surface=albedo*(.56+.57*geode+.33*s);
        if(in.kind>=138 && in.kind<144) {
            float band=noise(float2(tilt*2.,geode));
            surface*=mix(float3(.54,.39,.31),float3(1.27,1.16,1.01),band);
        }
        if(c.region==3.) surface=mix(surface,float3(.83,.91,.99),smoothstep(.51,.97,normal.y+.26*geode));
        if(c.region==0.) surface=mix(surface,float3(.16,.221,.083),smoothstep(.45,.96,normal.y)*smoothstep(.36,.79,s));
        float3 tangent=normalize(cross(normal,abs(normal.y)<.9?float3(0,1,0):float3(1,0,0)));
        normal=normalize(normal+.83*((grain.g-.5)*tangent+(grain.b-.5)*cross(tangent,normal))+.19*(s-.5)*float3(0,1,0));
        diffuse=saturate(dot(normal,sun));
        albedo=(surface+mica)*(.75+.38*grain.r)*(1.-.29*seam)*(1.-.43*wet);
        float fine=1.-smoothstep(.03,.12,length(fwidth(p)));
        albedo*=mix(.98,.34+.78*chip+.55*grit,fine)*(1.-.43*joint);
        albedo*=.72+.28*smoothstep(-.42,.31,in.rest.y);
        diffuse*=mix(1.,.74+.58*chip,fine);
        gloss=.022+.055*(1.-grain.a)+.36*wet;
    } else if(in.kind>=122 && in.kind<=133 && (in.kind&1u)) {
        float2 uv=in.uv;
        float blade=abs(2.*uv.x-1.);
        float fork=fract(uv.y*13.+blade*1.23);
        float fringe=noise(uv*float2(12.,23.)+in.rest.x);
        if(blade>.46+.63*fringe || (blade>.16 && fork<.29 && fringe<.56)) discard_fragment();
        float front=abs(dot(eye,normal));
        diffuse=.32+.42*abs(dot(sun,normal));
        float transmission=pow(saturate(dot(-eye,sun)),4.);
        albedo*=mix(float3(.39,.52,.59),float3(1.53,1.37,.82),saturate(in.rest.y*.83+fringe*.51));
        albedo*=.63+.3*fringe+.19*front;
        emissive=albedo*transmission*visibility*day;
        gloss=.015;
    } else if(in.kind>=64) {
        uint k=in.kind;
        bool glazing=k==66 || k==75 || k==86 || k==97;
        bool cylindrical=(k>=70 && k<=76) || k==137;
        bool cabin=k>=80 && k<=86;
        bool bark=in.finishID==3;
        float3 v=in.rest;
        float2 st=cabin ? float2(v.x+.5,in.uv.x) : in.uv;
        if(cylindrical || bark) st=float2(atan2(v.x,v.z)*.159155+.5,v.y+.5);
        float2 pattern=st*float2(cylindrical ? 12. : 4.,cabin ? 9. : 2.);
        float fade=1.-smoothstep(.084,.41,max(fwidth(pattern.x),fwidth(pattern.y)));
        constexpr sampler repeatTile(coord::normalized,address::repeat,filter::linear,mip_filter::linear);
        float4 sw=tiles.sample(repeatTile,st*float2(3.,1.5),in.finishID);
        float grain=sw.r-.48;
        float3 tangent=normalize(cross(normal,abs(normal.y)<.92 ? float3(0,1,0) : float3(1,0,0)));
        normal=normalize(normal+((sw.g-.5)*tangent+(sw.b-.5)*cross(tangent,normal))*(bark ? .95 : .37));
        diffuse=saturate(dot(normal,sun));
        float3 r=reflect(-eye,normal);
        float horizon=smoothstep(-.13,.36,r.y);
        float3 skyColor=mix(float3(.18,.105,.074),float3(.44,.69,.91),horizon);
        float grazing=pow(1.-saturate(dot(normal,eye)),4.);
        float2 cell=fract(pattern);
        float2 margin=min(cell,1.-cell);
        float bevel=min(margin.x,margin.y);
        float fw=clamp(fwidth(bevel),.005,.08);
        float seam=1.-smoothstep(.001,.014+fw,bevel);
        float wear=smoothstep(.03,.069,bevel)*(1.-smoothstep(.074,.089,bevel));
        float screw=1.-smoothstep(.011,.029,length(margin-float2(.066,.083)));
        float stamp=hash(floor(pattern)+float2(k,5.));
        if(glazing) {
            float windows=(k==66 || k==75) ? 1. : 0.;
            float pane=windows*smoothstep(.019,.064,margin.x)*smoothstep(.049,.11,margin.y);
            float warm=step(.68,stamp);
            float skyline=smoothstep(-.06,.17,r.y-.14*noise(r.xz*15.));
            albedo=albedo*.39+skyColor*(.18+.48*grazing+.12*skyline);
            albedo+=float3(.57,.74,.92)*exp(-abs(r.y-.19)*14.)*.26;
            albedo+=float3(.14,.18,.21)*smoothstep(.63,.85,cell.y)*pane;
            albedo*=1.-.66*seam*fade;
            emissive=mix(float3(.36,.66,.9),float3(1.,.6,.24),warm)*pane*(.12+.78*stamp)*(.32+.89*(1.-day));
            gloss=.67;
        } else if(bark || in.finishID==2 || in.finishID==5) {
            albedo*=.91+grain*(bark ? .96 : .3);
            gloss=.085;
        } else {
            bool steel=in.finishID==0;
            float dirt=noise(st*16.+grain*2.);
            float scuff=wear*smoothstep(.48,.73,dirt)*fade;
            float weather=noise(st*37.+sw.gb*4.);
            float chips=smoothstep(.59,.82,weather+.41*seam);
            float oxide=smoothstep(.39,.85,noise(st*float2(74.,8.)))*smoothstep(.08,.46,-v.y);
            albedo*=.91+.15*stamp+.21*grain-.081*dirt+.064*(weather-.5);
            albedo*=1.-.15*oxide;
            albedo=mix(albedo,float3(.46,.47,.48),(k==67 || k==136 ? .094 : .39)*chips*fade);
            albedo+=.12*(1.-smoothstep(.002,.014,abs(bevel-.029)))*fade;
            albedo*=1.-(.54*seam+.52*screw)*fade;
            albedo=mix(albedo,float3(.69,.67,.61),.47*scuff);
            gloss=(steel ? .57 : .32)*(.98-.74*sw.a);
            albedo+=skyColor*gloss*(.17+.48*grazing);
            if(k==79) {
                float2 cells=abs(fract(st*float2(14,8))-.5);
                albedo=float3(.039,.088,.21)+.41*step(.464,max(cells.x,cells.y))*fade+skyColor*.16;
            }
            if(k==67 || k==136) {
                albedo*=.76+.32*dirt;
                gloss=.084;
            }
            if(k==64 || cabin || k==88 || k==136) {
                float stripe=(1.-smoothstep(.016,.023,abs(st.x-.197)))*smoothstep(.07,.09,st.y)*(1.-smoothstep(.76,.8,st.y));
                float tag=step(.78,st.x)*step(st.x,.9)*step(.72,st.y)*step(st.y,.81)*step(.37,fract(st.x*38.));
                albedo=mix(albedo,float3(.98,.51,.092),max(stripe,tag*fade)*.87);
            }
        }
    } else if(in.kind==28) {
        float2 st=float2(in.local.x+in.local.y*.71,in.local.z-in.local.y*.59);
        float needle=noise(st*38.);
        float clump=noise(st*12.+in.local.y*7.);
        float leaf=needle*.61+clump*.39;
        if (leaf<.31+abs(in.uv.y-.57)*.22) discard_fragment();
        albedo*=.38+1.27*leaf;
        albedo+=float3(.092,.075,.018)*max(0.,leaf-.41)*2.;
        gloss=.025;
    } else if(in.paint.w<0.) {
        float3 p=in.local;
        normal=normalize(normal+.41*(noise(p.xz*6.+p.y)-.5));
        albedo=stone(albedo,p,normal,c.region)*(.77+.24*noise(p.xz*9.)+.22*noise(float2(p.x,p.y*5.)));
        gloss=.044;
    } else if(in.kind>=41) {
        // Rest-space pigment and growth rings stay attached through joint movement.
        float2 uv=in.uv;
        float bands=noise(uv*float2(22.,11.));
        float n=noise(uv*float2(120.,78.));
        float pore=noise(uv*float2(228.,157.));
        float seam=sin(uv.y*79.+3.*bands+.55*n);
        float lacquer=pow(saturate(.35*bands+.65*n),3.);
        bool bone=in.kind==62 || in.kind==45 || in.kind==49 || in.kind==44;
        bool tissue=in.kind==50 || in.kind==52 || in.kind==56;
        float joint=smoothstep(.0,.21,min(uv.y,1.-uv.y));
        if (in.kind==59) {
            gloss=.93;
            albedo*=.7+.4*n;
        } else if(in.kind==57 || in.kind==58) {
            gloss=.37+.19*bands;
            albedo*=.72+.31*n+.16*pore;
        } else if (in.kind==54) {
            float veins=smoothstep(.91,.998,abs(sin(uv.x*57.+bands*2.+uv.y*6.)));
            albedo*=.68+.63*bands-.32*veins;
            gloss=.31;
        } else {
            if (in.kind==41 || in.kind==42 || in.kind==53 || in.kind==55) {
                float plates=abs(fract(uv.x*11.+.18*bands-.25*uv.y)-.5);
                float crack=1.-smoothstep(.013,.048,plates);
                float lips=1.-smoothstep(.018,.055,abs(plates-.061));
                float shine=pow(saturate(1.-uv.y),4.);
                albedo*=.91-.26*crack+.19*lips;
                albedo+=float3(.29,.18,.088)*shine;
            }
            float groove=smoothstep(.72,.99,seam);
            float edge=pow(1.-abs(dot(normal,eye)),2.);
            albedo*=.64+.42*bands+.19*pore-.12*groove;
            albedo*=.74+.26*joint;
            albedo+=float3(.13,.073,.042)*lacquer+.065*edge*float3(.42,.7,.98);
            if(bone) albedo*=.68+.6*uv.y;
            gloss=tissue ? .57 : (bone ? .22 : .18+.21*lacquer);
            normal=normalize(normal+float3(n-.5,pore-.5,seam*.14)*.12);
        }
    } else if(in.kind>=17) {
        bool shell=(in.kind>=21 && in.kind<=23) || in.kind==29 || in.kind==30 || in.kind==37 || in.kind==39;
        float2 uv=in.uv;
        float grain=noise(uv*float2(135,49));
        float ribs=abs(sin(uv.x*50.265+sin(uv.y*6.)*float(shell)));
        float cut=1.-smoothstep(.014,.049,ribs);
        float edge=pow(abs(normal.y),6.);
        float rough=shell ? .28+.18*grain : .49-.27*edge;
        albedo*=.86+.23*grain-cut*.23;
        if (shell) {
            albedo+=float3(.16,.06,.017)*edge;
            albedo*=.78+.30*smoothstep(.04,.27,ribs);
        } else {
            float fleck=smoothstep(.72,.93,noise(uv*float2(62.,115.)));
            albedo=mix(albedo,float3(.58,.61,.63),fleck*edge*.56);
            albedo*=1.-.28*exp(-abs(uv.y-.81)*200.);
        }
        gloss=.56*(1.-rough);
        float3 r=reflect(-eye,normal);
        albedo+=gloss*float3(.11,.14,.17)*smoothstep(.12,.86,r.y);
    } else if(in.kind==8 || in.kind==7 || in.kind==13) {
        albedo=stone(albedo,in.local,normal,c.region);
        gloss=.012;
    } else if(in.kind==11) {
        float leaf=noise(in.local.xz*12.+in.local.y*4.);
        albedo*=.68+leaf*.57+in.local.y*.23;
        albedo+=float3(.08,.067,.014)*leaf;
        gloss=.015;
    } else if(in.kind==12) {
        float2 uv=float2(in.local.x+in.local.z,in.local.y)*float2(4.6,3.8);
        float2 tile=fract(uv);
        float pane=step(.15,tile.x)*step(.34,tile.y)*step(tile.y,.81);
        float r=hash(floor(uv)+in.pos.x-in.local.x);
        albedo*=.61+pane*.82+.25*tile.y;
        emissive+=mix(float3(.32,.65,.92),float3(.99,.58,.28),step(.90,r))*pane*step(.67,r)*(.29+.5*r);
        gloss=.32;
    } else if(in.kind==10) {
        float2 p=in.local.xz;
        float2 q=abs(p);
        float brushed=noise(p*float2(86.,4.));
        float track=smoothstep(.12,.39,abs(q.x-1.27));
        albedo*=.78+.11*track+.10*brushed+.09*noise(p*7.);
        float edge=min(2.43-q.x,1.92-q.y);
        if(edge<.022) albedo*=.61;
        float bolt=length(q-float2(2.27,1.76));
        if(bolt<.062) albedo*=bolt<.034?1.55:.39;
        float seam=abs(q.x+q.y-3.72);
        if(seam<.014) albedo*=.55;
        gloss=.24;
        float d=abs(in.pos.x);
        float3 strip=c.region==3.?float3(.16,.79,1.):c.region==4.?float3(1.,.22,.12):
                     c.region==5.?float3(.94,.21,.98):float3(1.,.58,.18);
        emissive+=strip*.39*exp(-abs(d-7.35)*2.1)*(.57+.62*brushed);
        if(c.region>=3.) {
            float streak=noise(float2(in.pos.x*5.,in.local.z*.23));
            float glint=pow(streak,3.)*exp(-abs(d-6.36)*.75);
            emissive+=strip*glint*.46;
        }
        if(c.region==6 || c.region==12 || c.region==16 || c.region==18) {
            float puddle=smoothstep(.45,.58,noise(p*1.4)+brushed*.18);
            gloss+=puddle*.42;
            albedo*=1.-.32*puddle;
            emissive+=puddle*pow(1.-abs(dot(eye,normal)),2.)*haze(c.region)*.52;
        }
    } else if(in.kind==14) {
        float3 q=in.local;
        float striation=abs(sin(19.*q.x+3.*sin(q.z*6.)));
        float seam=smoothstep(.89,.99,striation);
        albedo*=.82+.29*noise(q.xz*27.)-.24*seam;
        albedo+=float3(.084,.043,.017)*pow(abs(normal.x),3.);
        gloss=.33;
    } else if(in.kind==16) {
        float2 uv=in.pos.xz;
        uv.y-=c.time*7.2;
        float foam=fbm(uv*float2(1.2,.38)+c.time*.44);
        albedo=mix(float3(.035,.14,.18),float3(.31,.55,.62),foam);
        emissive+=smoothstep(.61,.75,foam)*.5;
        gloss=.64;
    } else if(in.kind==0 || in.kind==15 || in.kind==1) {
        float2 uv=float2(in.local.x+.37*in.local.z,in.local.y+.5*in.local.z);
        float grit=noise(uv*63.);
        float scratch=smoothstep(.72,.9,noise(uv*float2(15.,175.)));
        float wear=smoothstep(.39,.66,abs(normal.y))*(1.-smoothstep(.75,.99,abs(normal.y)));
        albedo=mix(albedo*(.82+.22*grit),float3(.52,.51,.48),.14*scratch+.35*wear);
        gloss=.16+wear*.35+scratch*.1;
    } else if(in.kind==9 || in.kind==2) {
        gloss=.40;
    }
    float3 lit=albedo*(ambient*(.77+.23*visibility)+key*diffuse*visibility);
    if(c.eye.z==6. && c.region==0.) {
        float3 fill=normalize(float3(.45,.55,1.));
        lit+=albedo*float3(.87,.96,1.)*(.25+.78*saturate(dot(normal,fill)));
        lit+=gloss*pow(saturate(dot(normal,normalize(eye+fill))),34.)*.56;
    }
    float rim=pow(1.-saturate(dot(normal,eye)),3.2);
    float spec=pow(saturate(dot(normal,normalize(eye+sun))),26.);
    lit+=gloss*(float3(1.,.89,.72)*spec*visibility+float3(.55,.74,.96)*rim);
    lit+=float3(.18,.13,.08)*rim*diffuse*visibility;
    lit*=mix(float3(.24,.38,.62),float3(1.),day);
    lit=mix(lit,albedo*1.26,saturate(in.paint.w))+emissive;
    if(in.kind!=8 && in.depth<37.) {
        for(int i=0;i<4;i++) {
            if(lights[i].pos.w<=0.) break;
            float3 delta=lights[i].pos.xyz-in.pos;
            float d=dot(delta,delta);
            float shade=saturate(dot(normal,delta*rsqrt(.01+d)));
            lit+=lights[i].color.rgb*(.22+.78*shade)*lights[i].pos.w/(1.+d*1.15);
        }
    }
    if(in.kind>=64 && in.kind!=134 && c.region==0. && c.eye.z!=6.) {
        float rimKey=pow(saturate(dot(normal,normalize(float3(.74,.41,.41)))),3.);
        lit+=albedo*rimKey*float3(.19,.29,.41)*(.56+.44*(1.-day));
    }
    float depth=in.depth;
    if(c.pitch>1.) depth=length(in.pos.xz)*.81;
    else if(c.region==0.) depth-=max(0.,c.eye.y-18.)*1.4;
    float fog=1.-exp(-pow(max(0.,depth-18.)*.022,1.46));
    // Preserve contrast along the causeway. The ridge and atmosphere close
    // the view together beyond the last hundred metres.
    if(c.region>0.) {
        float corridor=1.-smoothstep(8.,24.,abs(in.pos.x));
        float air=mix(fog,min(.53,fog*.56),corridor);
        fog=mix(air,1.0416667,smoothstep(86.,102.,-in.pos.z));
    }
    float3 mist=mix(haze(c.region),float3(.38,.52,.71),smoothstep(0.,18.,in.pos.y)*.50);
    if(c.region==0) mist+=float3(.28,.14,.04)*smoothstep(37.,72.,in.depth)*exp(-abs(in.pos.x+32.)*.075);
    if(in.kind==8 && c.region==3.) lit*=.83;
    mist*=mix(float3(.089,.19,.32),float3(1.),day);
    if (in.fade>0.) {
        float coverage=fract(52.982*fract(dot(floor(in.clip.xy),float2(.06711,.005837))));
        // Use the complementary subset of pixels for the approaching rig.
        bool overlap=c.region>0. && in.pos.z < -32. && in.pos.z > -50.;
        if (overlap && in.kind>=159 && in.kind<=165) coverage=1.-coverage;
        if (coverage<in.fade) discard_fragment();
        if (!overlap) fog=mix(fog,1.,in.fade*.67);
    }
    return float4(mix(lit,mist,fog*.96),1);
}

vertex Screen fullscreen(uint id [[vertex_id]]) {
    float2 uv=corners[id];
    return {float4(uv*float2(2,-2)+float2(-1,1),.99999,1),uv};
}
fragment float4 sky(Screen in [[stage_in]],constant Camera &c [[buffer(1)]]) {
    float2 uv=in.uv;
    float3 top=c.region==2?float3(.37,.17,.28):c.region>=3?float3(.044,.06,.23):float3(.06,.24,.48);
    float3 mist=haze(c.region);
    float3 col=mix(top,mist,smoothstep(.0,.31,uv.y));
    float2 grid=uv*float2(c.aspect,1)*115;
    col+=smoothstep(.986,1.,hash(floor(grid)))*(1-smoothstep(.01,.13,length(fract(grid)-.5)))*.75;
    float2 p=(uv-float2(.72+c.yaw*.47,.137))*float2(c.aspect,1.);
    float d=length(p);
    float2 r=rotate2(p,.25);
    float ring=length(r*float2(1.,6.));
    float disk=.106;
    if(d<disk+.004) {
        float3 n=float3(p/disk,sqrt(saturate(1.-dot(p,p)/(disk*disk))));
        float band=fbm(float2(n.x*2.-c.time*.008,r.y*149.+noise(p*25.)*.85));
        float3 planet=mix(float3(.36,.21,.30),float3(1.,.85,.59),band);
        float sunlit=smoothstep(-.5,.9,dot(n,normalize(float3(-.82,.7,.24))));
        planet*=.59+.72*sunlit;
        planet+=float3(.25,.58,.90)*pow(1.-n.z,2.3);
        col=mix(col,planet,(1.-smoothstep(disk-.001,disk,d))*.92);
    }
    col+=float3(.42,.54,.92)*exp(-abs(d-disk)*105.)*.24;
    if(r.y>0. || d>disk) col+=float3(.85,.69,.46)*smoothstep(.121,.124,ring)*(1.-smoothstep(.199,.201,ring))*(.43+.25*cos(ring*311.)+.12*sin(ring*1240.));
    float dist=length((uv-float2(.275+c.yaw*.44,.143))*float2(c.aspect,1.));
    float2 cloudUV=float2((uv.x-c.yaw*.36)*c.aspect-c.time*.009,uv.y*3.);
    float cloud=smoothstep(.45,.74,fbm(cloudUV*3.+fbm(cloudUV*7.)))*smoothstep(.03,.20,uv.y);
    col=mix(col,mist*1.08,cloud*.72);
    col+=float3(1,.62,.24)*(.61*exp(-dist*9.)+1.-smoothstep(.027,.028,dist));
    col*=mix(float3(.056,.12,.26),float3(1.),sunLevel(c));
    return float4(col,1);
}
vertex Screen overlayVertex(uint id [[vertex_id]], uint i [[instance_id]], constant Panel &p [[buffer(0)]],
                            constant Camera &c [[buffer(1)]], constant uchar *cells [[buffer(2)]]) {
    float2 uv=corners[id];
    float2 xy=p.rect.xy+p.rect.zw*uv;
    if(p.style==7) {
        xy.x+=float(i)*p.angle;
        uv.x=(float(cells[i])+uv.x)*p.radius;
    }
    float2 pos=xy/float2(c.width,c.height);
    return {float4(pos*float2(2,-2)+float2(-1,1),0,1),uv};
}
fragment float4 overlayFragment(Screen in [[stage_in]], constant Panel &p [[buffer(0)]], texture2d<float> glyph [[texture(0)]]) {
    constexpr sampler smp(coord::normalized,filter::linear);
    float a=p.opacity;
    if(p.style>0) {
        a*=glyph.sample(smp,in.uv).a;
    } else if(p.radius==-3.) {
        float2 edge=abs(in.uv*2.-1.);
        a*=pow(max(edge.x,edge.y),6.);
    } else if(p.radius==-5.) {
        float2 d=abs(2.*in.uv-1.);
        float edge=pow(max(d.x,d.y),4.);
        float side=1.-smoothstep(0.,.72,abs(in.uv.x-p.angle));
        a*=edge*(.11+.89*side)*(.25+.75*in.uv.y);
    } else if(p.radius==-4.) {
        a*=1-smoothstep(442./837.,1.,in.uv.x);
    } else if(p.radius==-6.) {
        // Adjacent spotlight masks share raster edges with no alpha falloff.
        return float4(rgb(p.color),a);
    } else if(p.radius<0) {
        a*=p.radius==-1 ? 1-in.uv.y : in.uv.y;
    } else {
        float2 h=p.rect.zw*.5;
        float2 q=abs(in.uv-.5)*p.rect.zw-h+p.radius;
        a*=saturate(.5+p.radius-length(max(q,0.))-min(max(q.x,q.y),0.));
    }
    return float4(rgb(p.color),a);
}

struct Effect {
    float4 clip [[position]];
    float2 uv;
    float4 paint;
    float phase;
    uint kind [[flat]];
};

vertex Effect effectVertex(uint id [[vertex_id]],uint i [[instance_id]],
                           device const Instance *effects [[buffer(0)]],constant Camera &c [[buffer(1)]]) {
    Instance m=effects[i];
    float2 uv=corners[id%6];
    float3 p=m.center;
    if(m.kind==7 && id>=6) {
        // Ballistic incandescent fragments. One emitter expands to 32 streaks
        // on device with stable per-particle speed and a single ground bounce.
        float2 seed=float2(id/6,floor(p.x*37.));
        float spin=hash(seed)*6.28318;
        float t=m.yaw;
        float speed=1.9+hash(seed+6.)*5.4;
        float3 v=float3(cos(spin),.34+hash(seed+9.),sin(spin))*speed;
        float3 d=v*t;
        d.y-=10.2*t*t;
        d.xz*=1.-.43*t;
        float3 dir=v-float3(0,20.4*t,0);
        if (d.y<-.43) {
            d.y=-.43-(d.y+.43)*.14;
            dir.y*=-.14;
        }
        float3 side=normalize(cross(dir,float3(c.eye)-p));
        float w=.022+.046*hash(seed+13.);
        p.y=.68;
        p+=d*min(1.61,m.size.x*.57)+side*(uv.x-.5)*w*(1.-uv.y)-dir*uv.y*.058;
        return {projectPoint(p,c),uv,float4(mix(rgb(m.color),float3(1.9,1.3,.62),.61),m.glow),0.,6};
    }
    if(m.kind==2) {
        // Two curved sectors per row of cells. Open at the bottom, no cap.
        uv=(float2((id/6)%20,id/120)+uv)/float2(20,2);
        float a=uv.x*2.*M_PI_F;
        float e=uv.y*1.5;
        p+=float3(cos(a)*cos(e),sin(e),sin(a)*cos(e))*float3(m.size)*.5;
    } else {
        float2 q=uv-.5;
        if(m.kind==3 || m.kind==4) p.xz+=q*float2(m.size.x,m.size.z);
        else if(m.kind==5) p.xy+=q*float2(m.size.x,m.size.y);
        else if(m.kind==6) {
            // A tapered streak from the leading point to the tail, facing the camera.
            float3 direction=m.size;
            float3 side=cross(direction,float3(c.eye)-p);
            side*=rsqrt(max(dot(side,side),1.e-8));
            p+=uv.y*direction+side*q.x*m.yaw*(1.36-uv.y);
        }
        else {
            float3 offset=float3(q*float2(m.size.x,m.size.y),0);
            offset.yz=rotate2(offset.yz,-c.pitch);
            offset.xz=rotate2(offset.xz,-c.yaw);
            p+=offset;
        }
    }
    return {projectPoint(p,c),uv,float4(rgb(m.color),m.glow),m.yaw,m.kind};
}

float hexEdge(float2 p) {
    float2 cell=float2(1.,1.73205);
    float2 a=fract(p/cell)*cell-cell*.5;
    float2 b=fract((p-cell*.5)/cell)*cell-cell*.5;
    float2 q=abs(dot(a,a)<dot(b,b)?a:b);
    float d=max(q.x,dot(q,float2(.5,.866)));
    return smoothstep(.453,.5,d);
}

fragment float4 effectFragment(Effect in [[stage_in]],constant Camera &c [[buffer(1)]]) {
    float2 q=in.uv*2.-1.;
    float d=length(q);
    float a=in.paint.a;
    float3 col=in.paint.rgb;
    if(in.kind==0) {
        a*=.62*exp(-5.*d*d)+.38*exp(-28.*d*d);
        col+=.5*exp(-18.*d*d);
    } else if(in.kind==1) {
        float2 uv=rotate2(q,in.phase)*2.5;
        float flow=fbm(uv+float2(.31,-.69)*c.time);
        float billow=fbm(uv*1.9+flow*2.4);
        col*=.67+billow*.75+.19*q.y;
        a*=smoothstep(.0,.65,1.-d+flow*.32-.16)*(.23+billow);
    } else if(in.kind==2) {
        float y=in.uv.y;
        float edge=hexEdge(in.uv*float2(28.,6.));
        float pulse=exp(-abs(y-fract(c.time*.62+in.phase))*24.);
        a*=(.095+.36*edge+.23*pulse+.58*exp(-y*13.))*(1.-smoothstep(.49,.97,y));
        col+=edge*.22;
    } else if(in.kind==3) {
        a*=1.-smoothstep(.05,1.,d);
    } else if(in.kind==4) {
        a*=exp(-abs(d-.86)*28.)+.31*smoothstep(.38,.87,d)*(1.-smoothstep(.87,.94,d));
    } else if(in.kind==7) {
        float t=in.phase;
        float2 uv=q*(2.8-1.9*t)+float2(0,t*3.);
        float turbulent=fbm(uv+noise(uv*2.9)+t);
        float heat=1.-d+.76*(turbulent-.46)-t*.67;
        col=mix(float3(.28,.125,.068),col*1.25,smoothstep(.04,.44,heat));
        col+=float3(1.1,.96,.78)*smoothstep(.40,.89,heat);
        a*=smoothstep(.01,.21,heat)*(1.-smoothstep(.78,.996,d));
    } else if(in.kind==6) {
        a*=(1.-smoothstep(.5,1.,abs(q.x)))*(1.-in.uv.y*in.uv.y);
        col+=float3(.5,.52,.34)*(1.-in.uv.y);
    } else {
        float stripe=fract(in.uv.y-c.time*.65);
        a*=(.19+.17*hexEdge(in.uv*float2(18.,7.))+.55*exp(-stripe*16.)+.39*pow(abs(q.x),6.));
    }
    return float4(col,saturate(a));
}


fragment float4 finish(Screen in [[stage_in]], texture2d<float> color [[texture(0)]], depth2d<float> sceneZ [[texture(1)]], constant Camera &c [[buffer(1)]]) {
    constexpr sampler smp(filter::linear,address::clamp_to_edge);
    float2 uv=in.uv;
    float2 px=1./float2(color.get_width(),color.get_height());
    float3 rgb0=color.sample(smp,uv).rgb;
    float3 halo=0.;
    for (uint i=0;i<8;i++) {
        float2 off=float2(cos(i*2.4),sin(i*2.4))*(1.5+.85*i);
        float3 b=color.sample(smp,uv+px*off).rgb;
        halo+=max(b-.78,0.);
    }
    float3 col=rgb0+.061*halo*max(.08,c.shimmer);
    // Opposing depth samples cancel slopes on open faces. Shade only
    // foreground contacts within a small physical radius of the surface.
    if(c.region==0.) {
        constexpr sampler tap(filter::nearest,address::clamp_to_edge);
        float z=.1/(1.0005-sceneZ.sample(tap,uv));
        float occlusion=0.;
        float footprint=clamp(.39*c.lens/z,.002,.026);
        for(uint i=0;i<4;i++) {
            float2 delta=float2(cos(i*2.4)/c.aspect,sin(i*2.4))*footprint*(.19+.22*i);
            float2 pair=float2(sceneZ.sample(tap,uv-delta),sceneZ.sample(tap,uv+delta));
            float2 d=z-.1/(1.0005-pair);
            d=clamp(d,-.12,.12)*(1.-smoothstep(.24,1.47,abs(d)));
            occlusion+=saturate((d.x+d.y-.009)*6.);
        }
        col*=1.-.107*occlusion;
    }
    float2 q=uv-.5;
    col*=1.06-.34*dot(q,q);
    col=col/(1.+max(0.,col-.74)*.84);
    return float4(col,1.);
}
