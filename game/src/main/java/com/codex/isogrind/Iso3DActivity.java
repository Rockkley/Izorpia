package com.codex.isogrind;

import android.app.Activity;
import android.content.Context;
import android.graphics.Bitmap;
import android.graphics.BitmapFactory;
import android.opengl.GLES20;
import android.opengl.GLSurfaceView;
import android.opengl.GLUtils;
import android.opengl.Matrix;
import android.os.Bundle;
import android.view.MotionEvent;
import android.view.View;
import android.widget.FrameLayout;

import java.io.InputStream;
import java.nio.ByteBuffer;
import java.nio.ByteOrder;
import java.nio.FloatBuffer;
import java.util.HashMap;
import java.util.Map;

import javax.microedition.khronos.egl.EGLConfig;
import javax.microedition.khronos.opengles.GL10;

/**
 * OpenGL ES 2.0 isometric world. World geometry is 3D; characters use
 * directional 2D sprite frames and are not rotated to face the camera.
 */
public class Iso3DActivity extends Activity {
    private WorldSurface surface;
    private Controls controls;

    @Override public void onCreate(Bundle state) {
        super.onCreate(state);
        getWindow().addFlags(android.view.WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON);
        getWindow().getDecorView().setSystemUiVisibility(5894 | 1024 | 512);
        FrameLayout root = new FrameLayout(this);
        surface = new WorldSurface(this);
        controls = new Controls(this);
        root.addView(surface);
        root.addView(controls);
        setContentView(root);
        controls.setRenderer(surface.renderer);
    }

    @Override protected void onPause() { super.onPause(); if (surface != null) surface.onPause(); }
    @Override protected void onResume() { super.onResume(); if (surface != null) surface.onResume(); }

    private static final class WorldSurface extends GLSurfaceView {
        final WorldRenderer renderer;
        WorldSurface(Context c) {
            super(c);
            setEGLContextClientVersion(2);
            renderer = new WorldRenderer(c);
            setRenderer(renderer);
            setRenderMode(GLSurfaceView.RENDERMODE_CONTINUOUSLY);
        }
    }

    private static final class Controls extends View {
        private WorldRenderer renderer;
        private final android.graphics.Paint p = new android.graphics.Paint(3);
        private final Map<Integer, Integer> active = new HashMap<>();
        private float density;
        Controls(Context c) { super(c); density = getResources().getDisplayMetrics().density; setLayerType(View.LAYER_TYPE_SOFTWARE, null); }
        void setRenderer(WorldRenderer r) { renderer = r; }
        @Override protected void onDraw(android.graphics.Canvas c) {
            super.onDraw(c);
            float w=getWidth(), h=getHeight(), d=density, r=34*d, y=h-54*d;
            drawButton(c,58*d,y,r,"◀");
            drawButton(c,142*d,y,r,"▶");
            drawButton(c,w-242*d,y,r,"НАЗАД");
            drawButton(c,w-151*d,y,r,"ШАГ");
            drawButton(c,w-58*d,y,r,"БЕГ");
            drawButton(c,w-58*d,h-142*d,27*d,"E");
            drawButton(c,w-115*d,92*d,24*d,"↶");
            drawButton(c,w-58*d,92*d,24*d,"↻");
            p.setTextSize(11*d); p.setColor(0xffe8efdc); p.setTextAlign(android.graphics.Paint.Align.LEFT);
            c.drawText("ИЗОРПИЯ • 3D",18*d,28*d,p);
            c.drawText("←/→ ПОВОРОТ ПЕРСОНАЖА  •  ↶/↻ КАМЕРА 45°",18*d,46*d,p);
            postInvalidateDelayed(100);
        }
        private void drawButton(android.graphics.Canvas c,float x,float y,float r,String s) {
            p.setColor(0xb9223928); p.setStyle(android.graphics.Paint.Style.FILL); c.drawCircle(x,y,r,p);
            p.setColor(0xffdce8c9); p.setStyle(android.graphics.Paint.Style.STROKE); p.setStrokeWidth(1.4f*density); c.drawCircle(x,y,r,p);
            p.setStyle(android.graphics.Paint.Style.FILL); p.setTextAlign(android.graphics.Paint.Align.CENTER);
            p.setTextSize((s.length()>3?9:15)*density); p.setFakeBoldText(true); c.drawText(s,x,y+5*density,p); p.setFakeBoldText(false);
        }
        private int hit(float x,float y) {
            float w=getWidth(),h=getHeight(),d=density;
            if (Math.hypot(x-(w-58*d),y-(h-142*d))<33*d) return 7;
            if (Math.hypot(x-(w-58*d),y-92*d)<29*d) return 6;
            if (Math.hypot(x-(w-115*d),y-92*d)<29*d) return 8;
            float cy=h-54*d;
            if (Math.hypot(x-58*d,y-cy)<42*d) return 1;
            if (Math.hypot(x-142*d,y-cy)<42*d) return 2;
            if (Math.hypot(x-(w-242*d),y-cy)<42*d) return 3;
            if (Math.hypot(x-(w-151*d),y-cy)<42*d) return 4;
            if (Math.hypot(x-(w-58*d),y-cy)<42*d) return 5;
            return 0;
        }
        @Override public boolean onTouchEvent(MotionEvent e) {
            int idx=e.getActionIndex(), id=e.getPointerId(idx), a=e.getActionMasked();
            if(a==MotionEvent.ACTION_DOWN||a==MotionEvent.ACTION_POINTER_DOWN) {
                int b=hit(e.getX(idx),e.getY(idx));
                if(b==1||b==2) { if(renderer!=null) renderer.rotateCamera(b==1?-1:1); }
                else if(b==6) { if(renderer!=null) renderer.rotateCamera(1); }
                else if(b==7) { if(renderer!=null) renderer.interact(); }
                else if(b>=3&&b<=5) { active.put(id,b); updateMove(); }
                return true;
            }
            if(a==MotionEvent.ACTION_UP||a==MotionEvent.ACTION_POINTER_UP||a==MotionEvent.ACTION_CANCEL) {
                if(a==MotionEvent.ACTION_CANCEL) active.clear(); else active.remove(id);
                updateMove(); return true;
            }
            return true;
        }
        private void updateMove() {
            boolean walk=false,run=false,back=false;
            for(int v:active.values()){ if(v==3)back=true; if(v==4)walk=true; if(v==5)run=true; }
            if(renderer!=null) renderer.setMovement(walk,run,back);
        }
    }

    private static final class WorldRenderer implements GLSurfaceView.Renderer {
        private final Context context;
        private final float[] projection=new float[16], view=new float[16], vp=new float[16], model=new float[16], mvp=new float[16];
        private FloatBuffer cubeBuffer, spriteBuffer;
        private int colorProgram, spriteProgram, texture;
        private int aPosColor,uMvpColor,uColor,aPosSprite,aUvSprite,uMvpSprite,uTexture;
        private int width=1,height=1;
        private volatile boolean walk,run,back;
        private float px=0f,pz=1.5f,heading=0f,moveClock=0f,frame=0f;
        private int camera=0;
        private boolean inside=false,doorOpen=false;
        private long last=0;
        private final float[] cube={
            0,0,0, 1,0,0, 1,1,0, 0,0,0, 1,1,0, 0,1,0,
            0,0,1, 1,1,1, 1,0,1, 0,0,1, 0,1,1, 1,1,1,
            0,0,0, 0,1,0, 0,1,1, 0,0,0, 0,1,1, 0,0,1,
            1,0,0, 1,0,1, 1,1,1, 1,0,0, 1,1,1, 1,1,0,
            0,1,0, 1,1,0, 1,1,1, 0,1,0, 1,1,1, 0,1,1,
            0,0,0, 0,0,1, 1,0,1, 0,0,0, 1,0,1, 1,0,0
        };
        private final float[] spriteVertices={
            -0.42f,0,0, 0,1,  0.42f,0,0, 1,1,  0.42f,1.45f,0, 1,0,
            -0.42f,0,0, 0,1,  0.42f,1.45f,0, 1,0, -0.42f,1.45f,0, 0,0
        };
        WorldRenderer(Context c){context=c;}
        @Override public void onSurfaceCreated(GL10 gl,EGLConfig config) {
            GLES20.glClearColor(0.43f,0.57f,0.48f,1f);
            GLES20.glEnable(GLES20.GL_DEPTH_TEST);
            GLES20.glEnable(GLES20.GL_BLEND);
            GLES20.glBlendFunc(GLES20.GL_SRC_ALPHA,GLES20.GL_ONE_MINUS_SRC_ALPHA);
            colorProgram=program("attribute vec3 a; uniform mat4 m; void main(){gl_Position=m*vec4(a,1.0);}",
                    "precision mediump float; uniform vec4 c; void main(){gl_FragColor=c;}");
            spriteProgram=program("attribute vec3 a; attribute vec2 t; uniform mat4 m; varying vec2 uv; void main(){uv=t;gl_Position=m*vec4(a,1.0);}",
                    "precision mediump float; varying vec2 uv; uniform sampler2D s; void main(){vec4 q=texture2D(s,uv); if(q.a<0.08) discard; gl_FragColor=q;}");
            aPosColor=GLES20.glGetAttribLocation(colorProgram,"a");uMvpColor=GLES20.glGetUniformLocation(colorProgram,"m");uColor=GLES20.glGetUniformLocation(colorProgram,"c");
            aPosSprite=GLES20.glGetAttribLocation(spriteProgram,"a");aUvSprite=GLES20.glGetAttribLocation(spriteProgram,"t");
            uMvpSprite=GLES20.glGetUniformLocation(spriteProgram,"m");uTexture=GLES20.glGetUniformLocation(spriteProgram,"s");
            cubeBuffer=buffer(cube);
            texture=loadTexture();
            last=System.nanoTime();
        }
        @Override public void onSurfaceChanged(GL10 gl,int w,int h) {
            width=Math.max(1,w);height=Math.max(1,h);GLES20.glViewport(0,0,width,height);
            float aspect=width/(float)height;
            Matrix.orthoM(projection,0,-8*aspect,8*aspect,-8,8,-40,40);
        }
        @Override public void onDrawFrame(GL10 gl) {
            long now=System.nanoTime();float dt=Math.min(0.05f,(now-last)/1e9f);last=now;
            update(dt);
            GLES20.glClear(GLES20.GL_COLOR_BUFFER_BIT|GLES20.GL_DEPTH_BUFFER_BIT);
            float angle=(float)(camera*Math.PI/4.0);
            float cx=px+(float)Math.sin(angle)*10f, cz=pz+(float)Math.cos(angle)*10f;
            Matrix.setLookAtM(view,0,cx,8.2f,cz,px,0.5f,pz,0,1,0);
            Matrix.multiplyMM(vp,0,projection,0,view,0);
            drawBox(-30,-0.18f,-30,60,0.18f,60,0.30f,0.43f,0.31f,1);
            drawGroundDetails();
            drawBuilding();
            drawSecondaryBuildings();
            drawEnvironment();
            drawPlayer(angle);
        }
        private void update(float dt) {
            float direction=back?-1f:1f;
            if(walk||run||back) {
                float speed=run?3.2f:1.65f;
                float dx=(float)Math.sin(heading)*speed*dt*direction;
                float dz=(float)Math.cos(heading)*speed*dt*direction;
                float nx=px+dx,nz=pz+dz;
                if(!blocked(nx,pz))px=nx;
                if(!blocked(px,nz))pz=nz;
                moveClock+=dt*(run?13f:8f);frame=(int)moveClock%4;
            } else { moveClock=0;frame=0; }
            inside=px>3.72f&&px<6.28f&&pz>3.72f&&pz<6.28f;
            if(inside)doorOpen=true;
        }
        void setMovement(boolean w,boolean r,boolean b){walk=w;run=r;back=b;}
        void rotateCamera(int d){camera=Math.floorMod(camera+d,8);}
        void rotateHeading(int d){heading+=d*(float)(Math.PI/4.0);}
        void interact(){
            float dist=(float)Math.hypot(px-5f,pz-6.5f);
            if(dist<2.1f){doorOpen=!doorOpen;}
            else if(inside){doorOpen=true;}
        }
        private boolean blocked(float x,float z) {
            float r=0.27f;
            // Four building walls, with a usable doorway in the south wall.
            if(x>3.5f-r&&x<6.5f+r&&z>3.5f-r&&z<3.5f+r)return true;
            if(x>3.5f-r&&x<6.5f+r&&z>6.5f-r&&z<6.5f+r) {
                if(Math.abs(x-5f)>0.72f)return true;
                if(!doorOpen)return true;
            }
            if(z>3.5f-r&&z<6.5f+r&&x>3.5f-r&&x<3.5f+r)return true;
            if(z>3.5f-r&&z<6.5f+r&&x>6.5f-r&&x<6.5f+r)return true;
            // Solid props: furniture, tree trunks and stones.
            if(inside) {
                if(x>3.85f&&x<5.20f&&z>3.88f&&z<4.72f)return true;
                if(x>5.38f&&x<6.22f&&z>4.78f&&z<5.62f)return true;
                if(x>4.03f&&x<4.78f&&z>5.48f&&z<6.22f)return true;
            }
            if(rectWall(x,z,-5f,-2f,2f,5f,r)||rectWall(x,z,8f,11.2f,-5f,-2f,r))return true;
            for(int i=0;i<18;i++){
                float tx=-7+(i*7%17),tz=-7+(i*11%19);
                if(tx>2.8f&&tx<7.2f&&tz>2.8f&&tz<7.2f)continue;
                if(Math.hypot(x-tx,z-tz)<0.43f)return true;
            }
            for(int i=0;i<12;i++){
                float rx=-8+(i*13%19),rz=-6+(i*5%17);
                if(Math.hypot(x-rx,z-rz)<0.38f)return true;
            }
            return false;
        }
        private boolean rectWall(float x,float z,float minX,float maxX,float minZ,float maxZ,float r) {
            boolean inX=x>=minX-r&&x<=maxX+r, inZ=z>=minZ-r&&z<=maxZ+r;
            if(inX&&Math.abs(z-minZ)<r)return true;
            if(inX&&Math.abs(z-maxZ)<r)return true;
            if(inZ&&Math.abs(x-minX)<r)return true;
            if(inZ&&Math.abs(x-maxX)<r)return true;
            return false;
        }
        private void drawGroundDetails() {
            for(int x=-7;x<10;x++)for(int z=-7;z<10;z++){
                if(Math.abs(x-z)<2){drawBox(x,0,z,1,0.025f,1,0.47f,0.43f,0.32f,1);}
            }
        }
        private void drawBuilding() {
            // Floor and inner room.
            drawBox(3.5f,0.03f,3.5f,3f,0.12f,3f,0.48f,0.39f,0.27f,1);
            // Back and side walls. The front wall is cut away while inside.
            if(!inside || !(camera>=3&&camera<=5))
                drawBox(3.5f,0.12f,3.5f,3f,2.25f,0.16f,0.68f,0.48f,0.32f,1);
            if(!inside || !(camera>=5&&camera<=7))
                drawBox(3.5f,0.12f,3.5f,0.16f,2.25f,3f,0.61f,0.42f,0.29f,1);
            if(!inside || !(camera>=1&&camera<=3))
                drawBox(6.34f,0.12f,3.5f,0.16f,2.25f,3f,0.61f,0.42f,0.29f,1);
            if(!inside || !(camera>=7||camera<=1)){
                drawBox(3.5f,0.12f,6.34f,0.78f,2.25f,0.16f,0.67f,0.46f,0.30f,1);
                drawBox(5.72f,0.12f,6.34f,0.78f,2.25f,0.16f,0.67f,0.46f,0.30f,1);
            } else {
                // Interior wall trim and floor detail remain visible in cutaway mode.
                drawBox(3.5f,0.12f,6.34f,0.45f,0.10f,0.16f,0.42f,0.31f,0.22f,1);
                drawBox(6.05f,0.12f,6.34f,0.45f,0.10f,0.16f,0.42f,0.31f,0.22f,1);
            }
            if(!inside) {
                // Two sloped roof planes meet at a raised ridge.
                drawRotatedBox(3.25f,2.70f,4.10f,3.5f,0.13f,1.92f,-25f,0.35f,0.19f,0.15f,1);
                drawRotatedBox(3.25f,2.70f,5.90f,3.5f,0.13f,1.92f,25f,0.35f,0.19f,0.15f,1);
                drawBox(3.25f,2.98f,4.93f,3.5f,0.16f,0.16f,0.29f,0.16f,0.13f,1);
            }
            // Door leaf swings open into the room.
            if(doorOpen) drawBox(4.25f,0.18f,5.55f,0.10f,1.95f,0.95f,0.34f,0.19f,0.10f,1);
            else drawBox(4.28f,0.18f,6.25f,1.44f,1.95f,0.10f,0.34f,0.19f,0.10f,1);
            // Windows, sills and interior furniture.
            drawBox(4.05f,1.0f,3.42f,0.72f,0.65f,0.06f,0.23f,0.58f,0.67f,1);
            drawBox(5.55f,1.0f,3.42f,0.72f,0.65f,0.06f,0.23f,0.58f,0.67f,1);
            drawBox(4.0f,0.20f,4.0f,1.05f,0.52f,0.58f,0.38f,0.22f,0.13f,1);
            drawBox(5.5f,0.20f,4.9f,0.62f,0.72f,0.62f,0.45f,0.29f,0.17f,1);
            drawBox(4.15f,0.20f,5.6f,0.55f,0.75f,0.55f,0.43f,0.27f,0.16f,1);
        }
        private void drawSecondaryBuildings() {
            drawHouseProp(-5.0f,2.0f,3.0f,3.0f);
            drawHouseProp(8.0f,-5.0f,3.2f,3.0f);
        }
        private void drawHouseProp(float x,float z,float w,float d) {
            drawBox(x,0.03f,z,w,0.12f,d,0.48f,0.39f,0.27f,1);
            drawBox(x,0.12f,z,w,2.05f,0.14f,0.65f,0.46f,0.31f,1);
            drawBox(x,0.12f,z,0.14f,2.05f,d,0.60f,0.41f,0.28f,1);
            drawBox(x+w-0.14f,0.12f,z,0.14f,2.05f,d,0.60f,0.41f,0.28f,1);
            drawBox(x,0.12f,z+d-0.14f,w*0.32f,2.05f,0.14f,0.66f,0.46f,0.30f,1);
            drawBox(x+w*0.68f,0.12f,z+d-0.14f,w*0.32f,2.05f,0.14f,0.66f,0.46f,0.30f,1);
            drawBox(x+w*0.32f,0.15f,z+d-0.22f,w*0.36f,1.9f,0.12f,0.31f,0.18f,0.11f,1);
            drawBox(x+0.55f,1.0f,z-0.04f,0.65f,0.55f,0.07f,0.22f,0.55f,0.65f,1);
            drawBox(x+w-1.20f,1.0f,z-0.04f,0.65f,0.55f,0.07f,0.22f,0.55f,0.65f,1);
            drawRotatedBox(x,2.45f,z+0.72f,w,0.13f,1.55f,-25f,0.34f,0.18f,0.14f,1);
            drawRotatedBox(x,2.45f,z+d-0.72f,w,0.13f,1.55f,25f,0.34f,0.18f,0.14f,1);
            drawBox(x,2.72f,z+d*0.48f,w,0.14f,0.14f,0.28f,0.15f,0.12f,1);
        }
        private void drawEnvironment() {
            // Varied low-poly trees, shrubs, stones and street lamps.
            for(int i=0;i<18;i++){
                float x=-7+(i*7%17),z=-7+(i*11%19);
                if((x>2.8f&&x<7.2f&&z>2.8f&&z<7.2f) ||\n                   (x>-5.7f&&x<-1.3f&&z>1.3f&&z<5.7f) ||\n                   (x>7.3f&&x<11.8f&&z>-5.7f&&z<-1.3f))continue;
                drawBox(x,0,z,0.16f,1.0f,0.16f,0.30f,0.19f,0.12f,1);
                drawBox(x-0.48f,0.72f,z-0.42f,1.12f,1.05f,1.0f,0.13f,0.34f,0.19f,1);
                drawBox(x-0.30f,1.35f,z-0.25f,0.72f,0.75f,0.72f,0.18f,0.43f,0.23f,1);
            }
            for(int i=0;i<12;i++){
                float x=-8+(i*13%19),z=-6+(i*5%17);
                drawBox(x,0.02f,z,0.42f,0.25f,0.36f,0.39f,0.39f,0.35f,1);
            }
            for(int i=0;i<5;i++){
                float x=-4+i*2.1f;
                drawBox(x,0,-2.4f,0.09f,2.5f,0.09f,0.20f,0.20f,0.18f,1);
                drawBox(x-0.18f,2.2f,-2.55f,0.45f,0.28f,0.45f,0.85f,0.76f,0.48f,1);
            }
        }
        private void drawPlayer(float cameraAngle) {
            if(texture==0){drawBox(px-0.18f,0.02f,pz-0.18f,0.36f,1.35f,0.36f,0.78f,0.55f,0.38f,1);return;}
            float rel=heading-cameraAngle;
            int col=Math.floorMod(Math.round(rel/(float)(Math.PI/4)),8);
            int row=Math.floorMod((int)frame,4);
            float u0=col/8f,u1=(col+1)/8f,v0=1f-row/4f,v1=1f-(row+1)/4f;
            float[] verts={
                -0.42f,0,0, u0,v1, 0.42f,0,0, u1,v1, 0.42f,1.45f,0, u1,v0,
                -0.42f,0,0, u0,v1, 0.42f,1.45f,0, u1,v0, -0.42f,1.45f,0, u0,v0
            };
            spriteBuffer=buffer(verts);
            drawSpritePlane(heading);
            // A second fixed world-axis plane prevents the sprite disappearing edge-on;
            // neither plane tracks or rotates toward the camera.
            drawSpritePlane(heading+(float)Math.PI/2f);
        }
        private void drawSpritePlane(float angle) {
            Matrix.setIdentityM(model,0);Matrix.translateM(model,0,px,0.02f,pz);
            Matrix.rotateM(model,0,(float)Math.toDegrees(angle),0,1,0);
            Matrix.multiplyMM(mvp,0,vp,0,model,0);
            GLES20.glUseProgram(spriteProgram);
            GLES20.glUniformMatrix4fv(uMvpSprite,1,false,mvp,0);
            GLES20.glActiveTexture(GLES20.GL_TEXTURE0);GLES20.glBindTexture(GLES20.GL_TEXTURE_2D,texture);
            GLES20.glUniform1i(uTexture,0);
            GLES20.glEnableVertexAttribArray(aPosSprite);GLES20.glEnableVertexAttribArray(aUvSprite);
            spriteBuffer.position(0);GLES20.glVertexAttribPointer(aPosSprite,3,GLES20.GL_FLOAT,false,20,spriteBuffer);
            spriteBuffer.position(3);GLES20.glVertexAttribPointer(aUvSprite,2,GLES20.GL_FLOAT,false,20,spriteBuffer);
            GLES20.glDrawArrays(GLES20.GL_TRIANGLES,0,6);
            GLES20.glDisableVertexAttribArray(aPosSprite);GLES20.glDisableVertexAttribArray(aUvSprite);
        }
        private void drawBox(float x,float y,float z,float sx,float sy,float sz,float r,float g,float b,float a) {
            Matrix.setIdentityM(model,0);Matrix.translateM(model,0,x,y,z);Matrix.scaleM(model,0,sx,sy,sz);
            Matrix.multiplyMM(mvp,0,vp,0,model,0);
            GLES20.glUseProgram(colorProgram);GLES20.glUniformMatrix4fv(uMvpColor,1,false,mvp,0);
            GLES20.glUniform4f(uColor,r,g,b,a);GLES20.glEnableVertexAttribArray(aPosColor);
            cubeBuffer.position(0);GLES20.glVertexAttribPointer(aPosColor,3,GLES20.GL_FLOAT,false,12,cubeBuffer);
            GLES20.glDrawArrays(GLES20.GL_TRIANGLES,0,36);GLES20.glDisableVertexAttribArray(aPosColor);
        }
        private void drawRotatedBox(float x,float y,float z,float sx,float sy,float sz,float angleX,float r,float g,float b,float a) {
            Matrix.setIdentityM(model,0);Matrix.translateM(model,0,x,y,z);
            Matrix.rotateM(model,0,angleX,1,0,0);Matrix.scaleM(model,0,sx,sy,sz);
            Matrix.multiplyMM(mvp,0,vp,0,model,0);
            GLES20.glUseProgram(colorProgram);GLES20.glUniformMatrix4fv(uMvpColor,1,false,mvp,0);
            GLES20.glUniform4f(uColor,r,g,b,a);GLES20.glEnableVertexAttribArray(aPosColor);
            cubeBuffer.position(0);GLES20.glVertexAttribPointer(aPosColor,3,GLES20.GL_FLOAT,false,12,cubeBuffer);
            GLES20.glDrawArrays(GLES20.GL_TRIANGLES,0,36);GLES20.glDisableVertexAttribArray(aPosColor);
        }
        private FloatBuffer buffer(float[] data) {
            FloatBuffer b=ByteBuffer.allocateDirect(data.length*4).order(ByteOrder.nativeOrder()).asFloatBuffer();
            b.put(data).position(0);return b;
        }
        private int loadTexture() {
            try(InputStream in=context.getAssets().open("characters/human_iso_walk_8dir.png")){
                Bitmap bmp=BitmapFactory.decodeStream(in);if(bmp==null)return 0;
                int[] t=new int[1];GLES20.glGenTextures(1,t,0);GLES20.glBindTexture(GLES20.GL_TEXTURE_2D,t[0]);
                GLES20.glTexParameteri(GLES20.GL_TEXTURE_2D,GLES20.GL_TEXTURE_MIN_FILTER,GLES20.GL_NEAREST);
                GLES20.glTexParameteri(GLES20.GL_TEXTURE_2D,GLES20.GL_TEXTURE_MAG_FILTER,GLES20.GL_NEAREST);
                GLES20.glTexParameteri(GLES20.GL_TEXTURE_2D,GLES20.GL_TEXTURE_WRAP_S,GLES20.GL_CLAMP_TO_EDGE);
                GLES20.glTexParameteri(GLES20.GL_TEXTURE_2D,GLES20.GL_TEXTURE_WRAP_T,GLES20.GL_CLAMP_TO_EDGE);
                GLUtils.texImage2D(GLES20.GL_TEXTURE_2D,0,bmp,0);bmp.recycle();return t[0];
            }catch(Exception e){return 0;}
        }
        private int program(String vs,String fs) {
            int v=shader(GLES20.GL_VERTEX_SHADER,vs),f=shader(GLES20.GL_FRAGMENT_SHADER,fs);
            int p=GLES20.glCreateProgram();GLES20.glAttachShader(p,v);GLES20.glAttachShader(p,f);GLES20.glLinkProgram(p);
            int[] ok=new int[1];GLES20.glGetProgramiv(p,GLES20.GL_LINK_STATUS,ok,0);
            if(ok[0]==0)throw new RuntimeException(GLES20.glGetProgramInfoLog(p));return p;
        }
        private int shader(int type,String src) {
            int s=GLES20.glCreateShader(type);GLES20.glShaderSource(s,src);GLES20.glCompileShader(s);
            int[] ok=new int[1];GLES20.glGetShaderiv(s,GLES20.GL_COMPILE_STATUS,ok,0);
            if(ok[0]==0)throw new RuntimeException(GLES20.glGetShaderInfoLog(s));return s;
        }
    }
}
