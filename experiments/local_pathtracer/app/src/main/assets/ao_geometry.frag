#version 300 es
precision highp float;
precision highp int;
in vec3 worldPos,worldNormal;
flat in int kind;
uniform int gameMaterials;
out vec4 color;
void main(){
    vec3 p=worldPos,n=normalize(worldNormal);
    if(!gl_FrontFacing)n=-n;
    if(dot(n,vec3(.65,1.55,1.77)-p)<0.)n=-n;
    // The catalog GLBs contain positions but no authored vertex normals.
    // Trimesh's generated smooth normals round off the sides of hard boxes.
    // Preserve legacy previews; P9 uses the actual triangle plane for this catalog.
    if(gameMaterials>=3&&kind==6){
        vec3 face=cross(dFdx(p),dFdy(p));
        float len2=dot(face,face);
        if(len2>1e-20){
            face*=inversesqrt(len2);
            if(dot(face,vec3(.65,1.55,1.77)-p)<0.)face=-face;
            n=face;
        }
    }

    color=vec4(n*.5+.5,1.);
}
