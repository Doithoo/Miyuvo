'use strict';
// The native renderer's two banks of square prisms and a wave mesh, in WebGL 2.
// Render the inverted geometry to a texture first; surface normals bend its reflection.
function waterRenderer(surface) {
  const gl = surface.getContext('webgl2', {
    alpha: true,
    antialias: true,
    premultipliedAlpha: true,
    powerPreference: 'low-power',
  });
  if (!gl) return null;
  const common = `#version 300 es
 precision highp float;
 uniform vec4 frame;
 uniform vec4 lamps[32];
 uniform float mirror;
 vec4 project(vec3 p){
  float yaw=.066*sin(frame.z*.27);
  vec2 rot=vec2(cos(yaw),sin(yaw));
  float x=dot(p.xz,rot), z=dot(p.zx,rot*vec2(1.,-1.));
  float pitch=.425, d=5.8;
  float w=d-z*cos(pitch)-p.y*sin(pitch);
  float aspect=frame.x/frame.y;
  float scale=d*min(.84,1.39/aspect);
  return vec4(x*scale,(p.y*cos(pitch)-z*sin(pitch))*scale*aspect-.19*w,w-3.,w);
 }
 vec3 tint(float x){return mix(vec3(.39,.77,.92),vec3(.70,.61,.98),smoothstep(-.94,.94,x));}
 `;
  function compile(type, source) {
    const shader = gl.createShader(type);
    gl.shaderSource(shader, common + source);
    gl.compileShader(shader);
    if (!gl.getShaderParameter(shader, gl.COMPILE_STATUS)) throw Error(gl.getShaderInfoLog(shader));
    return shader;
  }
  function program(v, f) {
    const p = gl.createProgram();
    for (const [type, src] of [
      [gl.VERTEX_SHADER, v],
      [gl.FRAGMENT_SHADER, f],
    ]) {
      const shader = compile(type, src);
      gl.attachShader(p, shader);
      gl.deleteShader(shader);
    }
    gl.linkProgram(p);
    if (!gl.getProgramParameter(p, gl.LINK_STATUS)) throw Error(gl.getProgramInfoLog(p));
    const vars = ['frame', 'lamps[0]', 'mirror'].map((n) => gl.getUniformLocation(p, n));
    return (data, t, bass, sign) => {
      gl.useProgram(p);
      gl.uniform4f(vars[0], surface.width, surface.height, t, bass);
      gl.uniform4fv(vars[1], data);
      gl.uniform1f(vars[2], sign);
    };
  }
  const prisms = program(
    `
 out vec2 uv;out vec3 pigment;flat out int face;
 const int indices[6]=int[](0,1,2,2,1,3);
 void main(){
  int k=indices[gl_VertexID%6];face=gl_VertexID/6;
  uv=vec2(k&1,k>>1);
  vec4 lamp=lamps[gl_InstanceID];
  vec2 xz=face<2?vec2(uv.x-.5,float(face)-.5):face<4?vec2(float(face)-2.5,uv.x-.5):uv-.5;
  float y=face<4?mix(-.018,lamp.z,uv.y):(face==4?lamp.z:-.018);
  xz=mat2(.81,-.586,.586,.81)*xz*lamp.w+lamp.xy;
  pigment=tint(lamp.x);
  gl_Position=project(vec3(xz.x,y*mirror,xz.y));
 }
 `,
    `
 in vec2 uv;in vec3 pigment;flat in int face;out vec4 result;
 void main(){
  float rim=min(uv.x,1.-uv.x);
  float v=uv.y;
  float lum=face<2?.94:.46;
  vec3 col=pigment*(lum*(.34+.55*v)+.20*exp(-abs(uv.x-.23)*7.)+.20*exp(-rim*19.));
  col+=vec3(.92,.95,1.)*(.29*exp(-rim*43.)+.48*pow(v,6.)+.37*exp(-v*8.));
  if(face>3) col=mix(pigment,vec3(1.),.56+.36*v)+.2*exp(-min(rim,min(v,1.-v))*35.);
  result=vec4(col,1.);
 }
 `,
  );
  const glow = program(
    `
 out vec2 local;out vec3 color;
 void main(){
  vec4 lamp=lamps[gl_InstanceID];
  local=vec2(gl_VertexID&1,gl_VertexID>>1)*2.-1.;
  vec4 c=project(vec3(lamp.x,lamp.z*mirror,lamp.y));
  c.xy+=local*vec2(1.,frame.x/frame.y)*min(1.15,2.2*frame.y/frame.x);
  gl_Position=c; color=tint(lamp.x)*(.09+.16*lamp.z);
 }
 `,
    `
 in vec2 local;in vec3 color;out vec4 result;
 void main(){float power=exp(-dot(local,local)*4.8);result=vec4(color*power,power*.22);}
 `,
  );
  const nx = 174,
    nz = 110;
  const waves = program(
    `
 out vec3 world;out vec3 normal;out float pool;
 void main(){
  int n=${nx + 1};
  vec2 xz=(vec2(gl_VertexID%n,gl_VertexID/n)/vec2(${nx}.,${nz}.)-.5)*vec2(3.8,3.6);
  float t=frame.z,bass=frame.w;
  float h=0.;pool=0.;vec2 slope=vec2(0.);
  for(int i=0;i<32;i++){
   vec2 delta=xz-lamps[i].xy;
   float r=sqrt(dot(delta,delta)+.0001);
   float force=lamps[i].z;
   pool+=exp(-r*14.)*(.25+force);
   float amp=(.00045+.005*force)*exp(-r*4.3);
   float phase=38.*r-t*7.+float(i)*.84;
   h+=amp*sin(phase);
   slope+=amp*(38.*cos(phase)-4.3*sin(phase))*delta/r;
  }
  for(int side=-1;side<=1;side+=2){
   vec2 delta=xz-vec2(.39,.16)*float(side);
   float r=sqrt(dot(delta,delta)+.0004);
   float a=34.*r-t*6.+float(side)*.47;
   float amp=(.0024+.008*bass)*exp(-1.35*r);
   h+=amp*sin(a);slope+=amp*(34.*cos(a)-1.35*sin(a))*delta/r;
  }
  for(int k=0;k<4;k++){
   float ang=float(k)*1.78+.53;
   vec2 axis=vec2(cos(ang),sin(ang));
   float omega=16.+float(k)*9.;
   float a=dot(xz,axis)*omega-t*(2.1+.65*float(k));
   float amp=(.001+.0016*bass)/(1.+float(k)*.94);
   h+=amp*sin(a);slope+=amp*omega*cos(a)*axis;
  }
  world=vec3(xz.x,h,xz.y);normal=normalize(vec3(-slope.x,1.,-slope.y));
  gl_Position=project(world);
 }
 `,
    `
 in vec3 world;in vec3 normal;in float pool;
 uniform sampler2D image;
 out vec4 result;
 void main(){
  vec2 xz=world.xz;
  vec2 fine=vec2(0.);
  for(int i=0;i<5;i++){
   float k=float(i),ang=k*2.31+1.44;
   vec2 axis=vec2(cos(ang),sin(ang));
   float phase=dot(xz,axis)*(65.+k*26.)-frame.z*(4.8+1.1*k)+k*33.;
   fine+=axis*cos(phase)*(.017-.0014*k);
  }
  vec3 n=normalize(normal+vec3(fine.x,0.,fine.y));
  vec3 view=normalize(vec3(0.,2.39,5.28)-world);
  vec3 ray=reflect(-view,n);
  vec2 uv=gl_FragCoord.xy/frame.xy;
  vec2 bend=vec2(n.x,n.z)*(.045+.135*smoothstep(-.24,.86,xz.y))*vec2(1.,frame.x/frame.y);
  vec2 tap=vec2(.0008+.003*smoothstep(-.1,.9,xz.y),0.);
  vec4 reflection=.5*texture(image,uv+bend)+.25*(texture(image,uv+bend+tap)+texture(image,uv+bend-tap));
  reflection*=(1.-smoothstep(.05,1.1,xz.y))*(.55+.4*clamp(.54-5.*n.z,0.,1.));
  vec3 ink=tint(xz.x);
  float f=pow(clamp(1.-dot(n,view),0.,1.),3.);
  vec3 col=mix(vec3(.012,.018,.038),ink*.47,clamp(.02+f+(.3-ray.y)*.82,0.,1.));
  float gleam=smoothstep(.32,.94,ray.y+.18*abs(ray.x));
  col+=mix(ink,vec3(1.),.7)*(.56*gleam*gleam+.34*pow(1.-gleam,11.)*f);
  col+=ink*(.34*pool+.24*pow(clamp(.5+3.3*n.z+1.3*n.x,0.,1.),7.));
  col=col*(1.-.46*reflection.a)+reflection.rgb*.91;
  float alpha=(1.-smoothstep(.84,1.74,length(xz*vec2(.88,1.11))))*(.65+.35*min(1.,pool+f+reflection.a));
  result=vec4(col*alpha,alpha);
 }
 `,
  );
  const triangles = new Uint16Array(nx * nz * 6);
  for (let z = 0, k = 0; z < nz; z++)
    for (let x = 0; x < nx; x++) {
      const a = z * (nx + 1) + x,
        b = a + nx + 1;
      triangles.set([a, a + 1, b, b, a + 1, b + 1], k);
      k += 6;
    }
  const grid = gl.createBuffer();
  gl.bindBuffer(gl.ELEMENT_ARRAY_BUFFER, grid);
  gl.bufferData(gl.ELEMENT_ARRAY_BUFFER, triangles, gl.STATIC_DRAW);
  const fb = gl.createFramebuffer(),
    depth = gl.createRenderbuffer(),
    texture = gl.createTexture();
  let w = 0,
    h = 0;
  function resize() {
    w = surface.width;
    h = surface.height;
    gl.viewport(0, 0, w, h);
    gl.bindFramebuffer(gl.FRAMEBUFFER, fb);
    gl.bindTexture(gl.TEXTURE_2D, texture);
    gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MIN_FILTER, gl.LINEAR);
    gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_S, gl.CLAMP_TO_EDGE);
    gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_T, gl.CLAMP_TO_EDGE);
    gl.texImage2D(gl.TEXTURE_2D, 0, gl.RGBA, w, h, 0, gl.RGBA, gl.UNSIGNED_BYTE, null);
    gl.framebufferTexture2D(gl.FRAMEBUFFER, gl.COLOR_ATTACHMENT0, gl.TEXTURE_2D, texture, 0);
    gl.bindRenderbuffer(gl.RENDERBUFFER, depth);
    gl.renderbufferStorage(gl.RENDERBUFFER, gl.DEPTH_COMPONENT16, w, h);
    gl.framebufferRenderbuffer(gl.FRAMEBUFFER, gl.DEPTH_ATTACHMENT, gl.RENDERBUFFER, depth);
    if (gl.checkFramebufferStatus(gl.FRAMEBUFFER) !== gl.FRAMEBUFFER_COMPLETE)
      throw Error('Reflection target unavailable');
  }
  return (data, t, bass) => {
    if (surface.width !== w || surface.height !== h) resize();
    for (const sign of [-1, 1]) {
      gl.bindFramebuffer(gl.FRAMEBUFFER, sign < 0 ? fb : null);
      gl.bindTexture(gl.TEXTURE_2D, sign < 0 ? null : texture);
      gl.clear(gl.COLOR_BUFFER_BIT | gl.DEPTH_BUFFER_BIT);
      gl.enable(gl.DEPTH_TEST);
      gl.disable(gl.BLEND);
      if (sign > 0) {
        waves(data, t, bass, sign);
        gl.drawElements(gl.TRIANGLES, triangles.length, gl.UNSIGNED_SHORT, 0);
      }
      prisms(data, t, bass, sign);
      gl.drawArraysInstanced(gl.TRIANGLES, 0, 36, 32);
      gl.enable(gl.BLEND);
      gl.blendFunc(gl.ONE, gl.ONE);
      gl.disable(gl.DEPTH_TEST);
      glow(data, t, bass, sign);
      gl.drawArraysInstanced(gl.TRIANGLE_STRIP, 0, 4, 32);
    }
  };
}

// A lighter projected view keeps playback responsive without a GPU.
function createScene(host) {
  const surface = host.querySelector('.water'),
    draw = host.querySelector('.silk'),
    c = draw.getContext('2d');
  const data = new Float32Array(128),
    samples = new Float32Array(32);
  let renderer,
    visible = false,
    running = false,
    still = false,
    job = 0,
    last = 0,
    mode = '',
    lost = false;
  function fallback() {
    host.classList.add('fallback');
    renderer = null;
  }
  surface.addEventListener('webglcontextlost', (e) => {
    e.preventDefault();
    lost = true;
    fallback();
    sync();
  });
  surface.addEventListener('webglcontextrestored', () => {
    lost = false;
    renderer = undefined;
    sync();
  });
  function resize() {
    const rect = host.getBoundingClientRect();
    const dpr = Math.min(devicePixelRatio, 1.65, 1720 / Math.max(rect.width, 1));
    const width = Math.round(rect.width * dpr),
      height = Math.round(rect.height * dpr);
    for (const canvas of [draw, surface])
      if (width && height && (canvas.width !== width || canvas.height !== height)) {
        canvas.width = width;
        canvas.height = height;
      }
  }
  function project(t) {
    const w = draw.width,
      h = draw.height,
      s = Math.min(w * 0.43, h * 0.74);
    c.clearRect(0, 0, w, h);
    c.save();
    c.translate(w / 2, h * 0.6);
    const fade = c.createRadialGradient(0, 0, 0, 0, 0, s * 1.22);
    fade.addColorStop(0, '#789ddb36');
    fade.addColorStop(1, '#5783ff00');
    c.scale(1, 0.32);
    c.fillStyle = fade;
    c.fillRect(-s * 1.3, -s * 1.3, s * 2.6, s * 2.6);
    for (let k = 0; k < 36; k++) {
      c.strokeStyle = 'rgba(172,206,255,' + 0.18 * (1 - k / 36) + ')';
      c.beginPath();
      c.ellipse(
        0,
        0,
        s * (0.1 + k / 31 + Math.sin(t * 0.4 + k) * 0.01),
        s * (0.1 + k / 31),
        0,
        0,
        Math.PI * 2,
      );
      c.stroke();
    }
    c.scale(1, 1 / 0.32);
    const order = Array.from({ length: 32 }, (_, i) => i * 4).sort((a, b) => data[a + 1] - data[b + 1]);
    for (const i of order) {
      const x = data[i],
        z = data[i + 1],
        p = s / (1 - 0.14 * z),
        r = p * 0.044,
        y = z * p * 0.42,
        height = data[i + 2] * p * 0.91;
      const g = c.createLinearGradient(0, y, 0, y + height);
      const color = x < 0 ? '#77bded' : '#a69be6';
      g.addColorStop(0, color + 'a0');
      g.addColorStop(1, color + '00');
      c.fillStyle = g;
      for (let j = 0; j < height; j += 3)
        c.fillRect(p * x - r + Math.sin(t * 4 + j * 0.95 + i) * j * 0.055, y + j, r * 2, 2);
      c.save();
      c.translate(p * x, y - height);
      for (const side of [-1, 1]) {
        const a = c.createLinearGradient(0, 0, 0, height);
        a.addColorStop(0, '#e6f5ff');
        a.addColorStop(0.35, color);
        a.addColorStop(1, '#878dbb');
        c.fillStyle = a;
        c.globalAlpha = side === 1 ? 0.91 : 0.54;
        c.beginPath();
        c.moveTo(0, r * 0.4);
        c.lineTo(side * r, 0);
        c.lineTo(side * r, height);
        c.lineTo(0, height + r * 0.4);
        c.fill();
      }
      c.globalAlpha = 1;
      c.fillStyle = '#eef8ff';
      c.beginPath();
      c.moveTo(-r, 0);
      c.lineTo(0, -r * 0.4);
      c.lineTo(r, 0);
      c.lineTo(0, r * 0.4);
      c.fill();
      c.restore();
    }
    c.restore();
  }
  function flat(t) {
    const w = draw.width,
      h = draw.height;
    c.clearRect(0, 0, w, h);
    if (mode === 'simple') return;
    const amp = (u) => samples[Math.min(31, Math.floor(Math.abs(u) * 31))];
    if (mode === 'strings') {
      c.lineWidth = 1.2;
      for (let j = 0; j < 22; j++) {
        c.beginPath();
        for (let k = 0; k <= 230; k++) {
          const u = k / 115 - 1;
          const y =
            Math.sin(u * 7 + t * 0.94 + j * 0.15) * 0.065 +
            Math.sin(u * 14 - j * 0.12 - t) * 0.024 +
            amp(u) * 0.057;
          c.lineTo((w * k) / 230, h * (0.76 + (y + 0.002 * j) * Math.cos(u * 1.5)));
        }
        c.strokeStyle = 'rgba(201,219,255,' + (0.15 + 0.54 * (1 - j / 22) ** 3) + ')';
        c.stroke();
      }
    } else {
      const count = w < 740 ? 84 : 151;
      for (let j = 0; j < count; j++) {
        const u = (2 * j) / count - 1;
        const height = h * (0.012 + (0.03 + 0.19 * amp(u)) * Math.cos(u * 1.57));
        const g = c.createLinearGradient(0, h * 0.87 - height, 0, h * 0.9);
        g.addColorStop(0, '#9ccaff00');
        g.addColorStop(0.72, '#d5dfffaa');
        g.addColorStop(0.85, 'white');
        g.addColorStop(1, '#afa1ed00');
        c.fillStyle = g;
        c.fillRect(((j + 0.5) * w) / count, h * 0.87 - height, (w / count) * 0.45, height + h * 0.03);
      }
    }
  }
  function frame(now) {
    job = 0;
    if (!visible) return;
    if (running && !still && mode !== 'simple') job = requestAnimationFrame(frame);
    if (now && now - last < (draw.width > 900 ? 32 : 41)) return;
    last = now;
    const t = still ? 1 : audio.currentTime;
    const levels = spectra.get(sessions[index].id);
    const base = Math.floor(t * 20) * 32;
    for (let j = 0; j < 32; j++) {
      const rest = 0.44 + 0.23 * Math.sin(j * 2.37) + 0.16 * Math.cos(j * 3.1);
      const target = !still && levels && t > 0 ? (levels[base + j] || 0) / 255 : rest;
      samples[j] = now ? samples[j] * 0.61 + target * 0.39 : target;
    }
    const bass = (samples[0] + samples[1] + samples[2]) / 3;
    if (mode !== 'water') {
      flat(t);
      return;
    }
    for (let i = 0; i < 32; i++) {
      const row = i >> 4,
        u = ((i % 16) - 7.5) / 8;
      const band = Math.floor(Math.abs(u) * 8) * 2 + 16 * row + (u > 0 ? 1 : 0);
      data[4 * i] = u * 0.965 + (row ? 0.021 : -0.021);
      data[4 * i + 1] = 0.16 * Math.sin(3.72 * u + 0.42) + (row ? 0.125 : -0.24);
      data[4 * i + 2] = 0.072 + (row ? 0.37 : 0.67) * (1 - 0.45 * u * u) * Math.pow(samples[band], 0.86);
      data[4 * i + 3] = 0.071;
    }
    if (renderer) {
      try {
        renderer(data, t, bass);
        return;
      } catch {
        fallback();
      }
    }
    project(t);
  }
  function sync() {
    cancelAnimationFrame(job);
    job = 0;
    if (!visible) return;
    mode = host.dataset.mode;
    resize();
    if (mode === 'water' && renderer === undefined && !lost) {
      try {
        renderer = waterRenderer(surface);
      } catch {
        fallback();
      }
      host.classList.toggle('fallback', !renderer);
    }
    frame(0);
  }
  new ResizeObserver(sync).observe(host);
  return {
    update(v, r, s) {
      visible = v;
      running = r;
      still = s;
      sync();
    },
  };
}
