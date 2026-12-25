package com.codex.isogrind;

import android.content.Context;
import android.opengl.GLES30;
import android.util.Log;

import org.json.JSONArray;
import org.json.JSONObject;

import java.io.ByteArrayOutputStream;
import java.io.InputStream;
import java.io.IOException;
import java.util.zip.GZIPInputStream;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.Map;

/**
 * Small, purpose-built glTF 2.0 binary loader for Izorpia's Blender exports.
 * It batches static environment primitives by material and CPU-skins the
 * low-poly player rig, keeping the runtime independent of external libraries.
 */
final class GlbAssetLoader {
    private static final String TAG = "IzorpiaGLB";
    private static final int FLOAT = 5126, UBYTE = 5121, USHORT = 5123, UINT = 5125;

    static final class Part {
        int vertexBuffer, indexBuffer, indexCount;
        float red, green, blue, emissive;
        float[] vertices;
        int[] indices;
        float[] sourcePositions, sourceNormals, sourceUv, sourceWeights;
        int[] sourceJoints;
        boolean skinned;
    }

    static final class Model {
        final ArrayList<Part> environment = new ArrayList<>();
        final ArrayList<Part> character = new ArrayList<>();
        final JSONArray nodes, skins;
        final JSONArray animations;
        final int[] parents;
        final float[][] baseT, baseR, baseS, inverseBind;
        final int[] joints;
        final Map<String,Integer> boneByName = new HashMap<>();
        final Map<String,ArrayList<AnimationChannel>> animationClips = new HashMap<>();
        final Map<String,Float> animationDurations = new HashMap<>();
        float lastHeadingStep = Float.NaN;
        float turnStartedAt = -1f;
        final int[] jointNodes;
        final float[][] global = new float[64][];
        String activeClip = "";
        float lastTime = -1f;

        Model(JSONObject env, JSONObject chr) throws Exception {
            readEnvironment(env);
            nodes = chr.getJSONArray("nodes");
            skins = chr.getJSONArray("skins");
            animations = chr.optJSONArray("animations");
            parents = new int[nodes.length()];
            baseT = new float[nodes.length()][];
            baseR = new float[nodes.length()][];
            baseS = new float[nodes.length()][];
            for (int i=0;i<parents.length;i++) {
                parents[i] = -1;
                JSONObject n=nodes.getJSONObject(i);
                baseT[i]=vector(n.optJSONArray("translation"),new float[]{0,0,0});
                baseR[i]=vector(n.optJSONArray("rotation"),new float[]{0,0,0,1});
                baseS[i]=vector(n.optJSONArray("scale"),new float[]{1,1,1});
                boneByName.put(n.optString("name",""),i);
                JSONArray children=n.optJSONArray("children");
                if(children!=null)for(int k=0;k<children.length();k++)parents[children.getInt(k)]=i;
            }
            JSONObject skin=skins.getJSONObject(0);
            JSONArray ja=skin.getJSONArray("joints");
            joints=new int[ja.length()];
            jointNodes=new int[ja.length()];
            for(int i=0;i<ja.length();i++){joints[i]=ja.getInt(i);jointNodes[i]=joints[i];}
            inverseBind=readMatrices(chr,skin.getInt("inverseBindMatrices"),joints.length);
            readCharacter(chr);
            readAnimations(chr);
        }

        private static final class AnimationChannel {
            int node, components;
            String path, interpolation;
            float[] times, values;
        }

        private void readAnimations(JSONObject doc) throws Exception {
            if (animations == null) return;
            for (int i=0;i<animations.length();i++) {
                JSONObject animation=animations.getJSONObject(i);
                String name=animation.optString("name","clip_"+i);
                JSONArray samplers=animation.getJSONArray("samplers");
                JSONArray channels=animation.getJSONArray("channels");
                ArrayList<AnimationChannel> parsed=new ArrayList<>();
                float duration=0f;
                for(int k=0;k<channels.length();k++) {
                    JSONObject channel=channels.getJSONObject(k);
                    JSONObject target=channel.getJSONObject("target");
                    JSONObject sampler=samplers.getJSONObject(channel.getInt("sampler"));
                    AnimationChannel out=new AnimationChannel();
                    out.node=target.getInt("node");
                    out.path=target.getString("path");
                    out.interpolation=sampler.optString("interpolation","LINEAR");
                    out.times=readFloats(doc,sampler.getInt("input"));
                    out.values=readFloats(doc,sampler.getInt("output"));
                    out.components=components(doc.getJSONArray("accessors").getJSONObject(sampler.getInt("output")).getString("type"));
                    if(out.times.length>0)duration=Math.max(duration,out.times[out.times.length-1]);
                    parsed.add(out);
                }
                animationClips.put(name,parsed);
                animationDurations.put(name,duration);
            }
        }

        void upload() {
            for(Part p:environment)uploadPart(p,false);
            for(Part p:character)uploadPart(p,true);
        }

        void updateCharacter(boolean moving, boolean running, float seconds, float headingStep) {
            if (Float.isNaN(lastHeadingStep)) lastHeadingStep=headingStep;
            float headingDelta=Math.abs(headingStep-lastHeadingStep);
            headingDelta=Math.min(headingDelta,Math.abs(8f-headingDelta));
            if (headingDelta>=3.5f) turnStartedAt=seconds;
            lastHeadingStep=headingStep;
            String clip=(turnStartedAt>=0f && seconds-turnStartedAt<animationDurations.getOrDefault("Turn_180",0f))
                    ? "Turn_180" : (moving ? (running ? "Run" : "Walk") : "Idle");
            ArrayList<AnimationChannel> tracks=animationClips.get(clip);
            if(tracks==null || tracks.isEmpty()) tracks=animationClips.get("Idle");
            if(tracks==null) return;
            activeClip=clip;lastTime=seconds;
            float duration=animationDurations.getOrDefault(clip,0f);
            float clipTime=clip.equals("Turn_180")?Math.max(0f,seconds-turnStartedAt):seconds;
            if(duration>0f && !clip.equals("Turn_180"))clipTime=clipTime%duration;
            float[][] translations=new float[baseT.length][];
            float[][] rotations=new float[baseR.length][];
            float[][] scales=new float[baseS.length][];
            for(int i=0;i<baseT.length;i++){translations[i]=baseT[i].clone();rotations[i]=baseR[i].clone();scales[i]=baseS[i].clone();}
            for(AnimationChannel track:tracks) {
                if(track.node<0||track.node>=parents.length)continue;
                float[] value=sample(track,clipTime);
                if("translation".equals(track.path))translations[track.node]=value;
                else if("rotation".equals(track.path))rotations[track.node]=value;
                else if("scale".equals(track.path))scales[track.node]=value;
            }
            float[][] matrices=new float[parents.length][];
            for(int i=0;i<parents.length;i++)globalMatrix(i,translations,rotations,scales,matrices);
            float[][] jointMatrices=new float[joints.length][];
            for(int i=0;i<joints.length;i++)jointMatrices[i]=multiply(matrices[joints[i]],inverseBind[i]);
            for(Part p:character) {
                int count=p.sourcePositions.length/3;
                float[] out=new float[count*8];
                for(int v=0;v<count;v++) {
                    float x=p.sourcePositions[v*3],y=p.sourcePositions[v*3+1],z=p.sourcePositions[v*3+2];
                    float nx=p.sourceNormals[v*3],ny=p.sourceNormals[v*3+1],nz=p.sourceNormals[v*3+2];
                    float ox=0,oy=0,oz=0,onx=0,ony=0,onz=0,total=0;
                    for(int k=0;k<4;k++) {
                        float w=p.sourceWeights[v*4+k];
                        int ji=p.sourceJoints[v*4+k];
                        if(w<=0f||ji<0||ji>=jointMatrices.length)continue;
                        float[] m=jointMatrices[ji];
                        ox+= (m[0]*x+m[4]*y+m[8]*z+m[12])*w;
                        oy+= (m[1]*x+m[5]*y+m[9]*z+m[13])*w;
                        oz+= (m[2]*x+m[6]*y+m[10]*z+m[14])*w;
                        onx+=(m[0]*nx+m[4]*ny+m[8]*nz)*w;
                        ony+=(m[1]*nx+m[5]*ny+m[9]*nz)*w;
                        onz+=(m[2]*nx+m[6]*ny+m[10]*nz)*w;
                        total+=w;
                    }
                    if(total<0.0001f){ox=x;oy=y;oz=z;onx=nx;ony=ny;onz=nz;}
                    float nl=(float)Math.sqrt(onx*onx+ony*ony+onz*onz);
                    if(nl>0.00001f){onx/=nl;ony/=nl;onz/=nl;}
                    int o=v*8;
                    out[o]=ox;out[o+1]=oy;out[o+2]=-oz;
                    out[o+3]=onx;out[o+4]=ony;out[o+5]=-onz;
                    out[o+6]=p.sourceUv[v*2];out[o+7]=p.sourceUv[v*2+1];
                }
                p.vertices=out;
                GLES30.glBindBuffer(GLES30.GL_ARRAY_BUFFER,p.vertexBuffer);
                java.nio.FloatBuffer fb=java.nio.ByteBuffer.allocateDirect(out.length*4)
                        .order(java.nio.ByteOrder.nativeOrder()).asFloatBuffer();
                fb.put(out).position(0);
                GLES30.glBufferSubData(GLES30.GL_ARRAY_BUFFER,0,out.length*4,fb);
            }
        }

        private void rotateBone(float[][] r,String name,float angle) {
            Integer i=boneByName.get(name);if(i==null)return;
            float[] d={ (float)Math.sin(angle*0.5f),0,0,(float)Math.cos(angle*0.5f) };
            r[i]=quatMultiply(baseR[i],d);
        }

        private float[] globalMatrix(int i,float[][] translations,float[][] rotations,float[][] scales,float[][] cache) {
            if(cache[i]!=null)return cache[i];
            float[] local=trs(translations[i],rotations[i],scales[i]);
            int parent=parents[i];
            cache[i]=parent<0?local:multiply(globalMatrix(parent,translations,rotations,scales,cache),local);
            return cache[i];
        }

        private float[] sample(AnimationChannel track,float time) {
            int count=track.times.length, components=track.components;
            if(count<=1)return slice(track.values,0,components);
            int left=0;
            while(left+1<count && track.times[left+1]<=time)left++;
            if("STEP".equals(track.interpolation) || left>=count-1)
                return slice(track.values,left*components,components);
            int right=left+1;
            float span=track.times[right]-track.times[left];
            float t=span<=1e-6f?0f:(time-track.times[left])/span;
            float[] a=slice(track.values,left*components,components);
            float[] b=slice(track.values,right*components,components);
            if("rotation".equals(track.path))return slerp(a,b,t);
            for(int i=0;i<components;i++)a[i]=a[i]+(b[i]-a[i])*t;
            return a;
        }

        private float[] slice(float[] source,int offset,int count) {
            float[] out=new float[count];
            System.arraycopy(source,offset,out,0,count);
            return out;
        }

        private float[] slerp(float[] a,float[] b,float t) {
            float dot=a[0]*b[0]+a[1]*b[1]+a[2]*b[2]+a[3]*b[3];
            float[] end=b;
            if(dot<0f){dot=-dot;end=new float[]{-b[0],-b[1],-b[2],-b[3]};}
            if(dot>0.9995f) {
                float[] q=new float[4];float len=0f;
                for(int i=0;i<4;i++){q[i]=a[i]+t*(end[i]-a[i]);len+=q[i]*q[i];}
                len=(float)Math.sqrt(len);for(int i=0;i<4;i++)q[i]/=Math.max(len,1e-7f);return q;
            }
            double theta=Math.acos(Math.max(-1f,Math.min(1f,dot)));
            double sin=Math.sin(theta);
            float wa=(float)(Math.sin((1f-t)*theta)/sin),wb=(float)(Math.sin(t*theta)/sin);
            return new float[]{wa*a[0]+wb*end[0],wa*a[1]+wb*end[1],wa*a[2]+wb*end[2],wa*a[3]+wb*end[3]};
        }

        private void readEnvironment(JSONObject doc) throws Exception {
            JSONArray ns=doc.getJSONArray("nodes"), meshes=doc.getJSONArray("meshes");
            JSONArray mats=doc.getJSONArray("materials");
            HashMap<Integer,Builder> batches=new HashMap<>();
            HashMap<Integer,float[]> colors=new HashMap<>();
            for(int i=0;i<ns.length();i++) {
                JSONObject node=ns.getJSONObject(i);if(!node.has("mesh"))continue;
                float[] transform=nodeMatrix(node);
                JSONObject mesh=meshes.getJSONObject(node.getInt("mesh"));
                JSONArray primitives=mesh.getJSONArray("primitives");
                for(int j=0;j<primitives.length();j++) {
                    JSONObject prim=primitives.getJSONObject(j);
                    int mat=prim.optInt("material",0);
                    JSONObject attrs=prim.getJSONObject("attributes");
                    float[] pos=readFloats(doc,attrs.getInt("POSITION"));
                    float[] nor=readFloats(doc,attrs.getInt("NORMAL"));
                    float[] uv=attrs.has("TEXCOORD_0")?readFloats(doc,attrs.getInt("TEXCOORD_0")):new float[(pos.length/3)*2];
                    int[] idx=prim.has("indices")?readInts(doc,prim.getInt("indices")):sequential(pos.length/3);
                    Builder b=batches.get(mat);if(b==null){b=new Builder();batches.put(mat,b);colors.put(mat,materialColor(mats,mat));}
                    int base=b.vertices.size()/8;
                    for(int v=0;v<pos.length/3;v++) {
                        float[] p=transformPoint(transform,pos[v*3],pos[v*3+1],pos[v*3+2]);
                        float[] n=transformNormal(transform,nor[v*3],nor[v*3+1],nor[v*3+2]);
                        p[2]=-p[2]; n[2]=-n[2];
                        b.vertex(p[0],p[1],p[2],n[0],n[1],n[2],uv[v*2],uv[v*2+1]);
                    }
                    for(int t=0;t+2<idx.length;t+=3){b.indices.add(base+idx[t]);b.indices.add(base+idx[t+2]);b.indices.add(base+idx[t+1]);}
                }
            }
            for(Map.Entry<Integer,Builder> e:batches.entrySet()) {
                Part p=part(e.getValue(),colors.get(e.getKey()),false);
                environment.add(p);
            }
        }

        private void readCharacter(JSONObject doc) throws Exception {
            JSONArray ns=doc.getJSONArray("nodes"), meshes=doc.getJSONArray("meshes"), mats=doc.getJSONArray("materials");
            for(int i=0;i<ns.length();i++) {
                JSONObject node=ns.getJSONObject(i);if(!node.has("mesh"))continue;
                JSONObject mesh=meshes.getJSONObject(node.getInt("mesh"));
                JSONArray primitives=mesh.getJSONArray("primitives");
                for(int j=0;j<primitives.length();j++) {
                    JSONObject prim=primitives.getJSONObject(j),attrs=prim.getJSONObject("attributes");
                    float[] pos=readFloats(doc,attrs.getInt("POSITION"));
                    float[] nor=readFloats(doc,attrs.getInt("NORMAL"));
                    float[] uv=attrs.has("TEXCOORD_0")?readFloats(doc,attrs.getInt("TEXCOORD_0")):new float[(pos.length/3)*2];
                    int[] ji=readInts(doc,attrs.getInt("JOINTS_0"));
                    float[] weights=readFloats(doc,attrs.getInt("WEIGHTS_0"));
                    int[] idx=prim.has("indices")?readInts(doc,prim.getInt("indices")):sequential(pos.length/3);
                    Builder b=new Builder();
                    for(int v=0;v<pos.length/3;v++)b.vertex(pos[v*3],pos[v*3+1],pos[v*3+2],
                            nor[v*3],nor[v*3+1],nor[v*3+2],uv[v*2],uv[v*2+1]);
                    for(int t=0;t+2<idx.length;t+=3){b.indices.add(idx[t]);b.indices.add(idx[t+2]);b.indices.add(idx[t+1]);}
                    Part p=part(b,materialColor(mats,prim.optInt("material",0)),true);
                    p.sourcePositions=pos;p.sourceNormals=nor;p.sourceUv=uv;p.sourceJoints=ji;p.sourceWeights=weights;
                    character.add(p);
                }
            }
        }
    }

    private static final class Builder {
        final ArrayList<Float> vertices=new ArrayList<>();
        final ArrayList<Integer> indices=new ArrayList<>();
        void vertex(float x,float y,float z,float nx,float ny,float nz,float u,float v) {
            vertices.add(x);vertices.add(y);vertices.add(z);vertices.add(nx);vertices.add(ny);vertices.add(nz);vertices.add(u);vertices.add(v);
        }
    }

    private static Part part(Builder b,float[] color,boolean skin) {
        Part p=new Part();p.vertices=new float[b.vertices.size()];
        for(int i=0;i<p.vertices.length;i++)p.vertices[i]=b.vertices.get(i);
        p.indices=new int[b.indices.size()];for(int i=0;i<p.indices.length;i++)p.indices[i]=b.indices.get(i);
        p.red=color[0];p.green=color[1];p.blue=color[2];p.emissive=color[3];p.skinned=skin;return p;
    }

    private static void uploadPart(Part p,boolean dynamic) {
        int[] ids=new int[2];GLES30.glGenBuffers(2,ids,0);p.vertexBuffer=ids[0];p.indexBuffer=ids[1];
        java.nio.FloatBuffer vb=java.nio.ByteBuffer.allocateDirect(p.vertices.length*4).order(java.nio.ByteOrder.nativeOrder()).asFloatBuffer();
        vb.put(p.vertices).position(0);GLES30.glBindBuffer(GLES30.GL_ARRAY_BUFFER,p.vertexBuffer);
        GLES30.glBufferData(GLES30.GL_ARRAY_BUFFER,p.vertices.length*4,vb,dynamic?GLES30.GL_DYNAMIC_DRAW:GLES30.GL_STATIC_DRAW);
        java.nio.IntBuffer ib=java.nio.ByteBuffer.allocateDirect(p.indices.length*4).order(java.nio.ByteOrder.nativeOrder()).asIntBuffer();
        ib.put(p.indices).position(0);GLES30.glBindBuffer(GLES30.GL_ELEMENT_ARRAY_BUFFER,p.indexBuffer);
        GLES30.glBufferData(GLES30.GL_ELEMENT_ARRAY_BUFFER,p.indices.length*4,ib,GLES30.GL_STATIC_DRAW);
        p.indexCount=p.indices.length;
    }

    static Model load(Context context) throws Exception {
        JSONObject env=readGlb(context,"models/environment.glb");
        JSONObject chr=readGlb(context,"models/character.glb");
        Model model=new Model(env,chr);
        if(model.environment.isEmpty()||model.character.isEmpty())throw new IllegalStateException("GLB exports contain no drawable geometry");
        return model;
    }

    private static JSONObject readGlb(Context c,String path) throws Exception {
        InputStream asset;
        boolean compressed;
        try {
            asset=c.getAssets().open(path+".gz");
            compressed=true;
        } catch (IOException missingCompressedAsset) {
            asset=c.getAssets().open(path);
            compressed=false;
        }
        ByteArrayOutputStream out=new ByteArrayOutputStream();
        try (InputStream in=compressed?new GZIPInputStream(asset):asset) {
            byte[] tmp=new byte[8192];int n;
            while((n=in.read(tmp))!=-1)out.write(tmp,0,n);
        }
        java.nio.ByteBuffer b=java.nio.ByteBuffer.wrap(out.toByteArray()).order(java.nio.ByteOrder.LITTLE_ENDIAN);
        if(b.getInt()!=0x46546c67||b.getInt()!=2)throw new IllegalStateException("Invalid GLB header: "+path);
        int total=b.getInt(),jsonLength=b.getInt(),jsonType=b.getInt();
        if(jsonType!=0x4e4f534a||jsonLength<=0||jsonLength>b.remaining())throw new IllegalStateException("Invalid GLB JSON chunk");
        byte[] json=new byte[jsonLength];b.get(json);
        JSONObject doc=new JSONObject(new String(json,java.nio.charset.StandardCharsets.UTF_8).trim());
        int binLength=b.getInt(),binType=b.getInt();
        if(binType!=0x004e4942||binLength<0||binLength>b.remaining())throw new IllegalStateException("Invalid GLB BIN chunk");
        byte[] bin=new byte[binLength];b.get(bin);doc.put("__binary",bin);
        return doc;
    }

    private static byte[] binary(JSONObject doc) throws Exception {
        return (byte[])doc.get("__binary");
    }

    private static float[] readFloats(JSONObject doc,int accessor) throws Exception {
        Access a=access(doc,accessor);float[] out=new float[a.count*a.components];
        for(int i=0;i<a.count;i++)for(int k=0;k<a.components;k++)out[i*a.components+k]=a.number(i,k);
        return out;
    }
    private static int[] readInts(JSONObject doc,int accessor) throws Exception {
        Access a=access(doc,accessor);int[] out=new int[a.count*a.components];
        for(int i=0;i<a.count;i++)for(int k=0;k<a.components;k++)out[i*a.components+k]=(int)a.number(i,k);
        return out;
    }
    private static float[][] readMatrices(JSONObject doc,int accessor,int count) throws Exception {
        float[] v=readFloats(doc,accessor);float[][] out=new float[count][16];
        for(int i=0;i<count;i++)System.arraycopy(v,i*16,out[i],0,16);return out;
    }

    private static final class Access {
        final byte[] data;final java.nio.ByteBuffer buffer;final int offset,stride,count,components,type;final boolean normalized;
        Access(byte[] d,int o,int s,int c,int n,int t,boolean norm){data=d;buffer=java.nio.ByteBuffer.wrap(d).order(java.nio.ByteOrder.LITTLE_ENDIAN);offset=o;stride=s;count=c;components=n;type=t;normalized=norm;}
        float number(int i,int k) {
            int p=offset+i*stride+k*bytes(type);java.nio.ByteBuffer b=buffer;
            if(type==FLOAT)return b.getFloat(p);
            if(type==USHORT){int v=b.getShort(p)&65535;return normalized?v/65535f:v;}
            if(type==UBYTE){int v=data[p]&255;return normalized?v/255f:v;}
            if(type==UINT){long v=b.getInt(p)&0xffffffffL;return normalized?(float)(v/4294967295.0):(float)v;}
            throw new IllegalArgumentException("Unsupported glTF component type "+type);
        }
    }
    private static Access access(JSONObject doc,int index) throws Exception {
        JSONArray accs=doc.getJSONArray("accessors"),views=doc.getJSONArray("bufferViews");
        JSONObject a=accs.getJSONObject(index),v=views.getJSONObject(a.getInt("bufferView"));
        int comp=a.getInt("componentType"),count=a.getInt("count"),components=components(a.getString("type"));
        int stride=v.optInt("byteStride",components*bytes(comp));
        return new Access(binary(doc),v.optInt("byteOffset",0)+a.optInt("byteOffset",0),stride,count,components,comp,a.optBoolean("normalized",false));
    }
    private static int components(String t){switch(t){case "SCALAR":return 1;case "VEC2":return 2;case "VEC3":return 3;case "VEC4":return 4;case "MAT4":return 16;default:throw new IllegalArgumentException("Unsupported accessor type "+t);}}
    private static int bytes(int t){return t==UBYTE?1:(t==USHORT?2:4);}
    private static int[] sequential(int n){int[] a=new int[n];for(int i=0;i<n;i++)a[i]=i;return a;}

    private static float[] materialColor(JSONArray mats,int i) throws Exception {
        if(i<0||i>=mats.length())return new float[]{1,1,1,0};
        JSONObject m=mats.getJSONObject(i),p=m.optJSONObject("pbrMetallicRoughness");
        JSONArray c=p==null?null:p.optJSONArray("baseColorFactor");
        JSONArray e=m.optJSONArray("emissiveFactor");
        return new float[]{c==null?1:c.optDouble(0,1f)>1?1:(float)c.optDouble(0,1),
                c==null?1:(float)c.optDouble(1,1),(float)(c==null?1:c.optDouble(2,1)),
                e==null?0:(float)Math.max(e.optDouble(0,0),Math.max(e.optDouble(1,0),e.optDouble(2,0)))};
    }
    private static float[] vector(JSONArray a,float[] d) throws Exception {
        if(a==null)return d.clone();float[] r=new float[a.length()];for(int i=0;i<r.length;i++)r[i]=(float)a.getDouble(i);return r;
    }
    private static float[] nodeMatrix(JSONObject n) throws Exception {
        if(n.has("matrix"))return vector(n.getJSONArray("matrix"),identity());
        return trs(vector(n.optJSONArray("translation"),new float[]{0,0,0}),
                vector(n.optJSONArray("rotation"),new float[]{0,0,0,1}),
                vector(n.optJSONArray("scale"),new float[]{1,1,1}));
    }
    private static float[] transformPoint(float[] m,float x,float y,float z) {
        return new float[]{m[0]*x+m[4]*y+m[8]*z+m[12],m[1]*x+m[5]*y+m[9]*z+m[13],m[2]*x+m[6]*y+m[10]*z+m[14]};
    }
    private static float[] transformNormal(float[] m,float x,float y,float z) {
        float a=m[0]*x+m[4]*y+m[8]*z,b=m[1]*x+m[5]*y+m[9]*z,c=m[2]*x+m[6]*y+m[10]*z;
        float l=(float)Math.sqrt(a*a+b*b+c*c);return l<1e-6f?new float[]{0,1,0}:new float[]{a/l,b/l,c/l};
    }
    private static float[] identity(){return new float[]{1,0,0,0,0,1,0,0,0,0,1,0,0,0,0,1};}
    private static float[] trs(float[] t,float[] q,float[] s) {
        float x=q[0],y=q[1],z=q[2],w=q[3],xx=x*x,yy=y*y,zz=z*z,xy=x*y,xz=x*z,yz=y*z,wx=w*x,wy=w*y,wz=w*z;
        return new float[]{(1-2*(yy+zz))*s[0],(2*(xy+wz))*s[0],(2*(xz-wy))*s[0],0,
                (2*(xy-wz))*s[1],(1-2*(xx+zz))*s[1],(2*(yz+wx))*s[1],0,
                (2*(xz+wy))*s[2],(2*(yz-wx))*s[2],(1-2*(xx+yy))*s[2],0,t[0],t[1],t[2],1};
    }
    private static float[] multiply(float[] a,float[] b) {
        float[] r=new float[16];
        for(int c=0;c<4;c++)for(int row=0;row<4;row++)r[c*4+row]=a[row]*b[c*4]+a[4+row]*b[c*4+1]+a[8+row]*b[c*4+2]+a[12+row]*b[c*4+3];
        return r;
    }
    private static float[] quatMultiply(float[] a,float[] b) {
        return new float[]{a[3]*b[0]+a[0]*b[3]+a[1]*b[2]-a[2]*b[1],
                a[3]*b[1]-a[0]*b[2]+a[1]*b[3]+a[2]*b[0],
                a[3]*b[2]+a[0]*b[1]-a[1]*b[0]+a[2]*b[3],
                a[3]*b[3]-a[0]*b[0]-a[1]*b[1]-a[2]*b[2]};
    }

    private GlbAssetLoader() {}
}
