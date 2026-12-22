extension WaterRenderer {
  static let shader = """
  #include <metal_stdlib>
  using namespace metal;

  struct Scene {
    float4 screen; // pixels, audio travel, bass
    float4 ink, light, options; // dark, mirror sign, grid subdivisions
  };

  // World axes are x across, y up, z towards the viewer. Both passes use
  // exactly the same pinhole camera, including the small energy-driven yaw.
  float4 project(float3 p, constant Scene& s) {
    float angle = .09*sin(s.screen.z*.39);
    float2 st = float2(cos(angle),sin(angle));
    float x = dot(p.xz,st);
    float z = dot(p.zx,st*float2(1,-1));
    float pitch = .558, d = 6.2;
    float w = d-z*cos(pitch)-p.y*sin(pitch);
    float y = p.y*cos(pitch)-z*sin(pitch);
    float scale = d*.745;
    return float4(x*scale,y*scale*s.screen.x/s.screen.y-.121*w,w*.96-3.,w);
  }

  float3 pigment(float x, constant Scene& s) {
    float3 left = mix(float3(.10,.84,.98),s.ink.rgb,.30);
    float3 right = mix(float3(.60,.49,1.),s.light.rgb,.40);
    return mix(left,right,smoothstep(-.83,.74,x));
  }

  constant uint corners[6] = {0,1,2,2,1,3};
  float2 faceUV(uint index) {
    uint p = corners[index%6];
    return float2(p&1,p>>1);
  }

  struct Glass {
    float4 position [[position]];
    float2 uv;
    float3 tint;
    float face;
    float height;
  };

  vertex Glass glassVertex(uint id [[vertex_id]], uint i [[instance_id]],
                           constant Scene& s [[buffer(0)]], constant float4* lamps [[buffer(1)]]) {
    float4 lamp = lamps[i];
    float2 uv = faceUV(id), xy = uv-.5;
    uint face = id/6;
    float3 p;
    if (face<2) p = float3(xy.x,uv.y,face==0?.5:-.5);
    else if (face<4) p = float3(face==2?.5:-.5,uv.y,xy.x);
    else p = float3(xy.x,face==4?1.:0.,xy.y);
    float theta = .61;
    float2 axis = float2(cos(theta),sin(theta));
    p.xz = float2(dot(p.xz,axis),dot(p.zx,axis*float2(1,-1)))*lamp.w + lamp.xy;
    p.y = mix(-.038,lamp.z,p.y)*s.options.y;
    return {project(p,s),uv,pigment(lamp.x,s),float(face),lamp.z};
  }

  fragment float4 glassFragment(Glass p [[stage_in]], constant Scene& s [[buffer(0)]]) {
    float2 uv = p.uv;
    float3 tint = p.tint, pearl = mix(tint,float3(1.),.85);
    float rim = min(uv.x,1.-uv.x);
    float v = saturate((uv.y*(p.height+.038)-.038)/p.height);
    float facing = p.face < 1.5 ? 1. : .41;
    float3 outColor = tint*(.17+facing*(.22+v*.54));
    outColor += tint*(.29*exp(-abs(uv.x-.22)*7.)+.42*exp(-rim*19.));
    outColor += pearl*(.23*exp(-rim*43.)+.41*pow(v,6.)+.42*exp(-v*7.));
    if (p.face>3.5) {
      rim = min(rim,min(uv.y,1.-uv.y));
      outColor = mix(tint,pearl,.56+.33*uv.y)+.28*exp(-rim*25.);
    }
    return float4(outColor,1.);
  }

  struct Halo { float4 position [[position]]; float2 uv; float3 tint; float reach; };
  vertex Halo glowVertex(uint id [[vertex_id]], uint i [[instance_id]],
                         constant Scene& s [[buffer(0)]], constant float4* lamps [[buffer(1)]]) {
    float4 lamp = lamps[i];
    float2 uv = faceUV(id)*2.-1.;
    float3 p = float3(lamp.x,lamp.z*s.options.y,lamp.y);
    float4 center = project(p,s);
    center.xy += uv*float2(1,s.screen.x/s.screen.y)*.72;
    return {center,uv,pigment(lamp.x,s),lamp.z};
  }
  fragment float4 glowFragment(Halo p [[stage_in]], constant Scene& s [[buffer(0)]]) {
    float power = exp(-dot(p.uv,p.uv)*5.5)*(.068+.13*p.reach)*(.51+.49*s.options.x);
    return float4(p.tint*power,power*.7);
  }

  struct Water {
    float4 position [[position]];
    float3 world;
    float3 normal;
    float glow;
  };
  // Circular waves from the feet of the lamps. Integrate the spatial
  // derivatives of the damped waves to obtain a matching normal per vertex.
  vertex Water waterVertex(uint id [[vertex_id]], constant Scene& s [[buffer(0)]],
                           constant float4* lamps [[buffer(1)]]) {
    uint n = uint(s.options.z)+1;
    float2 xz = (float2(id%n,id/n)/s.options.z-.5)*float2(3.02,2.86);
    float t = s.screen.z, bass = s.screen.w;
    float h = 0., pool = 0.;
    float2 slope = 0.;
    for (int i=0;i<32;i++) {
      float2 delta = xz-lamps[i].xy;
      float r = sqrt(dot(delta,delta)+.0001);
      float force = lamps[i].z;
      pool += exp(-r*13.)*(.28+force);
      float amp = (.0004+.0045*force)*exp(-r*4.1);
      float angle = 42.*r - t*9. + float(i)*.84;
      h += amp*sin(angle);
      slope += amp*(42.*cos(angle)-4.1*sin(angle))*delta/r;
    }
    // The two sub-bass wave fronts cross and dissipate towards the edge.
    for (int side=-1;side<=1;side+=2) {
      float2 delta = xz - float2(float(side)*.39,float(side)*.16);
      float r = sqrt(dot(delta,delta)+.0004);
      float a = 35.*r - t*7. + float(side)*.47;
      float amp = (.0024+.007*bass)*exp(-1.4*r);
      h += amp*sin(a);
      slope += amp*(35.*cos(a)-1.4*sin(a))*delta/r;
    }
    for(int k=0;k<4;k++) {
      float2 axis = float2(cos(k*1.78+.53),sin(k*1.78+.53));
      float omega = 15.+float(k)*10.;
      float angle = dot(xz,axis)*omega - t*(3.2+.76*float(k));
      float amplitude = (.0010+.0013*bass)/(1.+float(k)*.94);
      h += amplitude*sin(angle);
      slope += amplitude*omega*cos(angle)*axis;
    }
    float3 p = float3(xz.x,h,xz.y);
    return {project(p,s),p,normalize(float3(-slope.x,1.,-slope.y)),pool};
  }

  fragment float4 waterFragment(Water p [[stage_in]], constant Scene& s [[buffer(0)]],
                                texture2d<float> mirror [[texture(0)]]) {
    constexpr sampler linearSampler(coord::normalized, address::clamp_to_edge, filter::linear);
    float dark = s.options.x;
    float2 xz = p.world.xz;
    float mask = 1.-smoothstep(.68,1.33,length(xz*float2(.95,1.07)));
    // Short cross waves add small-scale detail to the displaced mesh.
    float t = s.screen.z;
    float2 fine = 0.;
    for (int i=0;i<6;i++) {
      float k = float(i);
      float2 axis = float2(cos(k*2.31+1.44),sin(k*2.31+1.44));
      float phase = dot(xz,axis)*(65.+k*26.)-t*(6.8+1.1*k)+k*33.;
      fine += axis*cos(phase)*(.013-.0014*k);
    }
    float3 n = normalize(p.normal+float3(fine.x,0.,fine.y));
    float3 view = normalize(float3(0.,3.16,5.34)-p.world);
    float3 bounce = reflect(-view,n);
    float2 uv = p.position.xy/s.screen.xy;
    float2 bend = float2(n.x,-n.z)*(.030+.080*smoothstep(-.14,.86,xz.y));
    float2 tap = float2(.0008+.0043*smoothstep(-.1,.90,xz.y),0);
    float4 reflection = .42*mirror.sample(linearSampler,uv+bend);
    reflection += .21*(mirror.sample(linearSampler,uv+bend+tap)+mirror.sample(linearSampler,uv+bend-tap));
    reflection += .08*(mirror.sample(linearSampler,uv+bend+tap.yx)+mirror.sample(linearSampler,uv+bend-tap.yx));
    reflection *= (1.-smoothstep(.04,1.03,xz.y))*(.54+.44*saturate(.56-5.*n.z));
    float3 tint = pigment(xz.x,s);
    float fresnel = pow(saturate(1.-dot(n,view)),3.);
    float3 low = mix(float3(.35,.49,.71),float3(.02,.05,.15),dark);
    float3 high = mix(float3(.91,.97,1.),float3(.26,.56,.94),dark);
    float3 col = mix(low,high,saturate(.16+fresnel+(.43-bounce.y)*.82));
    float key = pow(saturate(dot(bounce,normalize(float3(-.48,.63,-.67)))),31.);
    float fill = pow(saturate(dot(bounce,normalize(float3(.59,.49,-.69)))),48.);
    col += (.76*key+.65*fill)*mix(tint,float3(1.),.7);
    float gleam = smoothstep(.36,.97,bounce.y+.18*abs(bounce.x));
    col += mix(tint,float3(1.),.8)*(.44*gleam*gleam+.45*pow(1.-gleam,11.)*fresnel);
    float shimmer = pow(saturate(.5+3.3*n.z+1.3*n.x),7.);
    col += mix(tint,float3(1.),.72)*shimmer*.32;
    col += tint*.36*p.glow;
    col = col*(1.-.46*reflection.a)+reflection.rgb*(.78+.2*fresnel);
    float opacity = mask*(.64+.35*saturate(p.glow+reflection.a+fresnel));
    return float4(saturate(col)*opacity,opacity);
  }
  """
}
