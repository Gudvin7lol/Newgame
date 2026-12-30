#version 300 es
uniform highp float cameraTanHalf;
uniform highp vec3 cameraEye;
precision highp float;
layout(location=0) in vec3 position;
layout(location=1) in vec3 normal;
layout(location=2) in vec3 baseColor;
layout(location=3) in float surfaceId;
layout(location=4) in float materialId;
layout(location=5) in vec2 texCoord;
layout(location=6) in vec4 projectFinishParams;
layout(location=7) in float projectRowStagger;
flat out vec4 projectFinish;
flat out float projectStagger;
uniform float yaw;
uniform float pitch;
uniform float aspect;
uniform int projectPlanView,projectTopView,projectElevationView;
uniform vec4 elevationFrame,elevationBounds;
uniform float elevationDepth;
uniform float projectOrthoHalf;
uniform vec2 jitterNdc;
out vec3 worldPos;
out vec3 worldNormal;
out vec3 albedo;
flat out int kind;
flat out int materialKind;
out vec2 refUV;
void main(){
    vec3 f=normalize(vec3(sin(yaw)*cos(pitch),sin(pitch),-cos(yaw)*cos(pitch)));
    vec3 r=normalize(cross(f,vec3(0,1,0))),up=cross(r,f);
    vec3 delta=position-cameraEye;
    float z=dot(delta,f);
    // Orbit camera can be tens of metres from a measured apartment.
    float farPlane=projectPlanView==1?150.:10.;
    float depthA=(farPlane+.01)/(farPlane-.01),depthB=2.*farPlane*.01/(farPlane-.01);
    if(projectElevationView==1){
        float halfHeight=max(.02,projectOrthoHalf);
        float d=-dot(delta.xz,elevationBounds.zw);
        gl_Position=vec4(dot(delta.xz,elevationFrame.zw)/(halfHeight*aspect),delta.y/halfHeight,2.*d/elevationDepth-1.,1.);
    }else if(projectTopView==1){
        // Fixed north-up plan: parallel rays, no perspective distortion.
        float halfHeight=max(.02,projectOrthoHalf);
        gl_Position=vec4(delta.x/(halfHeight*aspect),-delta.z/halfHeight,(-delta.y)*2./150.-1.,1.);
    }else gl_Position=vec4(dot(delta,r)/(cameraTanHalf*aspect),dot(delta,up)/cameraTanHalf,depthA*z-depthB,z);
    gl_Position.xy+=jitterNdc*gl_Position.w;
    worldPos=position;worldNormal=normal;albedo=baseColor;kind=int(surfaceId+.5);materialKind=int(materialId+.5);refUV=texCoord;projectFinish=projectFinishParams;projectStagger=projectRowStagger;
}
