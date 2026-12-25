package com.codex.isogrind;

import android.content.Context;
import android.graphics.Bitmap;
import android.graphics.Canvas;
import android.graphics.Color;
import android.graphics.Paint;
import android.opengl.GLES30;
import android.opengl.GLSurfaceView;
import android.opengl.GLUtils;
import android.opengl.Matrix;
import android.util.Log;
import android.util.Base64;

import java.io.ByteArrayOutputStream;
import java.io.ByteArrayInputStream;
import java.io.IOException;
import java.io.InputStream;
import java.util.zip.GZIPInputStream;
import java.nio.ByteBuffer;
import java.nio.ByteOrder;
import java.nio.FloatBuffer;
import java.nio.IntBuffer;
import java.util.ArrayList;
import java.util.Random;

import javax.microedition.khronos.egl.EGLConfig;
import javax.microedition.khronos.opengles.GL10;

/**
 * A real GLES 3.0 world renderer. Geometry lives in world space, lighting is
 * evaluated per fragment from surface normals, and directional shadows are
 * rendered into a depth texture before the lit camera pass.
 */
final class IsometricGLSurfaceView extends GLSurfaceView {
    private final WorldRenderer worldRenderer;

    IsometricGLSurfaceView(Context context) {
        super(context);
        setEGLContextClientVersion(3);
        setEGLConfigChooser(8, 8, 8, 8, 16, 0);
        setPreserveEGLContextOnPause(true);
        worldRenderer = new WorldRenderer(context);
        setRenderer(worldRenderer);
        setRenderMode(GLSurfaceView.RENDERMODE_CONTINUOUSLY);
        setFocusable(false);
        setFocusableInTouchMode(false);
    }

    void setGameState(float playerX, float playerZ, float cameraX, float cameraZ,
                      float cameraStep, float headingStep, float flashlightAimStep,
                      float gameHours, boolean flashlightOn, boolean moving,
                      boolean running, int animationFrame) {
        worldRenderer.setState(playerX, playerZ, cameraX, cameraZ, cameraStep,
                headingStep, flashlightAimStep, gameHours, flashlightOn,
                moving, running, animationFrame);
    }

    boolean hasFailed() { return worldRenderer.hasFailed(); }

    private static final class GameState {
        final float playerX, playerZ, cameraX, cameraZ, cameraStep, headingStep;
        final float flashlightAimStep, gameHours;
        final boolean flashlightOn, moving, running;
        final int animationFrame;

        GameState(float px, float pz, float cx, float cz, float cameraStep,
                  float headingStep, float aim, float hours, boolean flashlight,
                  boolean moving, boolean running, int frame) {
            playerX = px; playerZ = pz; cameraX = cx; cameraZ = cz;
            this.cameraStep = cameraStep; this.headingStep = headingStep;
            flashlightAimStep = aim; gameHours = hours;
            flashlightOn = flashlight; this.moving = moving;
            this.running = running; animationFrame = frame;
        }
    }

    private static final class WorldRenderer implements GLSurfaceView.Renderer {
        private static final String TAG = "IzorpiaGLES";
        private static final int SHADOW_SIZE = 1536;
        private static final int MAT_GRASS = 0, MAT_ROAD = 1, MAT_PLASTER = 2,
                MAT_WOOD = 3, MAT_BRICK = 4, MAT_ROOF = 5, MAT_STONE = 6,
                MAT_LEAVES = 7, MAT_METAL = 8, MAT_GLASS = 9, MAT_COUNT = 10;
        private static final float[] HOUSE_X = {-10f,-4.2f,4.2f,10f,-10f,-4.2f,4.2f,10f,-15f,15f,-10f,10f};
        private static final float[] HOUSE_Z = {-8f,-8f,-8f,-8f,8f,8f,8f,8f,0f,0f,-16f,16f};
        private static final float[] HOUSE_W = {4.85f,3.65f,4.55f,3.85f,4.25f,4.75f,3.75f,4.90f,4.95f,3.95f,3.55f,4.65f};
        private static final float[] HOUSE_D = {4.25f,4.05f,4.15f,5.05f,5.10f,3.80f,4.65f,4.10f,4.35f,5.15f,4.50f,3.75f};
        private static final float[] HOUSE_ROT = {0.02f,-0.06f,0.15f,-0.03f,-0.16f,0.04f,-0.20f,0.08f,0.24f,-0.18f,-0.08f,0.19f};
        private static final float[] HOUSE_HEIGHT = {1.62f,1.22f,1.43f,1.76f,1.48f,1.30f,1.58f,1.38f,1.56f,1.66f,1.24f,1.50f};
        private static final int[] HOUSE_STYLE = {0,1,2,3,2,3,0,1,3,2,1,0};
        private static final float[] LAMP_X = {-2.8f,2.8f,0f,0f,-6.1f,6.1f,-6.1f,6.1f};
        private static final float[] LAMP_Z = {0f,0f,-3f,3f,-13f,-13f,13f,13f};
        private static final float[] LAMP_H = {2.55f,2.55f,2.55f,2.55f,2.45f,2.45f,2.45f,2.45f};
        private static final int[] MATERIAL_TINT = {
                0xffffffff, 0xffb99c72, 0xffeadcc5, 0xff8f6141, 0xffc1a084,
                0xffb7a29a, 0xffaaa69a, 0xffffffff, 0xff555b58, 0xffffffff
        };

        private final Context context;
        private volatile GameState state = new GameState(0f,0f,0f,0f,0f,0f,0f,8f,false,false,false,0);
        private final float[] view = new float[16], projection = new float[16],
                viewProjection = new float[16], lightView = new float[16],
                lightProjection = new float[16], lightViewProjection = new float[16],
                model = new float[16];
        private final float[] sunDirection = new float[3], lampPositions = new float[24],
                lampColors = new float[24], lampRadii = new float[8];
        private final ArrayList<Mesh> meshes = new ArrayList<>();
        private final ArrayList<BlenderHouseMesh> blenderHouseMeshes = new ArrayList<>();
        private final Builder[] builders = new Builder[MAT_COUNT];
        private final int[] textures = new int[MAT_COUNT];
        private Mesh cubeMesh, sphereMesh;
        private int litProgram, shadowProgram;
        private int shadowFramebuffer, shadowTexture;
        private int houseWhiteTexture;
        private int surfaceWidth = 1, surfaceHeight = 1;
        private long lastFrameNs;
        private float elapsedSeconds;
        private volatile boolean ready;
        private volatile boolean failed;
        private boolean shadowAvailable;

        WorldRenderer(Context context) { this.context = context.getApplicationContext(); }

        boolean hasFailed() { return failed; }

        void setState(float px, float pz, float cx, float cz, float cameraStep,
                      float headingStep, float aim, float hours, boolean flashlight,
                      boolean moving, boolean running, int frame) {
            state = new GameState(px, pz, cx, cz, cameraStep, headingStep, aim,
                    hours, flashlight, moving, running, frame);
        }

        @Override public void onSurfaceCreated(GL10 ignored, EGLConfig config) {
            ready = false;
            failed = false;
            try {
                GLES30.glClearColor(0.19f, 0.25f, 0.20f, 1f);
                GLES30.glEnable(GLES30.GL_DEPTH_TEST);
                GLES30.glDepthFunc(GLES30.GL_LEQUAL);
                GLES30.glDisable(GLES30.GL_CULL_FACE);
                GLES30.glEnable(GLES30.GL_BLEND);
                GLES30.glBlendFunc(GLES30.GL_SRC_ALPHA, GLES30.GL_ONE_MINUS_SRC_ALPHA);
                litProgram = createProgram(LIT_VERTEX, LIT_FRAGMENT);
                shadowProgram = createProgram(SHADOW_VERTEX, SHADOW_FRAGMENT);
                buildWorld();
                uploadTextures();
                createHouseWhiteTexture();
                createShadowTarget();
                int glError = GLES30.glGetError();
                if (glError != GLES30.GL_NO_ERROR) {
                    throw new IllegalStateException("OpenGL initialization error: 0x" + Integer.toHexString(glError));
                }
                ready = true;
                Log.i(TAG, "OpenGL ES 3.0 world renderer initialized; shadows=" + shadowAvailable);
            } catch (Throwable error) {
                failed = true;
                ready = false;
                Log.e(TAG, "OpenGL initialization failed; Canvas fallback will be used", error);
            }
        }

        @Override public void onSurfaceChanged(GL10 ignored, int width, int height) {
            surfaceWidth = Math.max(1, width);
            surfaceHeight = Math.max(1, height);
            GLES30.glViewport(0, 0, surfaceWidth, surfaceHeight);
        }

        @Override public void onDrawFrame(GL10 ignored) {
            if (!ready || failed) return;
            try {
            long now = System.nanoTime();
            float dt = lastFrameNs == 0L ? 0.016f :
                    Math.min(0.05f, (now - lastFrameNs) / 1_000_000_000f);
            lastFrameNs = now;
            elapsedSeconds += dt;
            GameState s = state;
            updateSun(s.gameHours);
            updateLamps();

            float yaw = -s.cameraStep * ((float)Math.PI / 4f);
            float diagonalX = (float)Math.cos(yaw) - (float)Math.sin(yaw);
            float diagonalZ = (float)Math.sin(yaw) + (float)Math.cos(yaw);
            float invSqrt2 = 0.70710678f;
            diagonalX *= invSqrt2; diagonalZ *= invSqrt2;
            float sway = s.moving ? (float)Math.sin(elapsedSeconds * (s.running ? 7.0f : 4.8f)) * 0.09f :
                    (float)Math.sin(elapsedSeconds * 0.75f) * 0.025f;
            float targetX = s.cameraX;
            float targetZ = s.cameraZ;
            float eyeX = targetX + diagonalX * 15.5f + (float)Math.cos(yaw) * sway;
            float eyeZ = targetZ + diagonalZ * 15.5f + (float)Math.sin(yaw) * sway;
            float eyeY = 15.8f + (s.moving ? 0.10f * (float)Math.sin(elapsedSeconds * 2f) : 0f);
            Matrix.setLookAtM(view, 0, eyeX, eyeY, eyeZ, targetX, 0.3f, targetZ, 0f, 1f, 0f);
            float aspect = (float)surfaceWidth / (float)surfaceHeight;
            Matrix.perspectiveM(projection, 0, 46f, aspect, 0.12f, 110f);
            Matrix.multiplyMM(viewProjection, 0, projection, 0, view, 0);

            float lightX = s.cameraX, lightZ = s.cameraZ;
            float sunY = Math.max(0.14f, sunDirection[1]);
            float shadowY = Math.max(0.18f, sunY);
            float shadowLength = (float)Math.sqrt(sunDirection[0]*sunDirection[0] +
                    shadowY*shadowY + sunDirection[2]*sunDirection[2]);
            float shadowX = sunDirection[0]/shadowLength;
            float shadowZ = sunDirection[2]/shadowLength;
            float upY = (Math.abs(shadowX) < 0.04f && Math.abs(shadowZ) < 0.04f) ? 0f : 1f;
            float upZ = upY == 0f ? 1f : 0f;
            Matrix.setLookAtM(lightView, 0,
                    lightX + shadowX * 48f, shadowY * 48f + 1.0f,
                    lightZ + shadowZ * 48f,
                    lightX, 0f, lightZ, 0f, upY, upZ);
            Matrix.orthoM(lightProjection, 0, -34f, 34f, -34f, 34f, 1f, 85f);
            Matrix.multiplyMM(lightViewProjection, 0, lightProjection, 0, lightView, 0);

            if (shadowAvailable) renderShadowMap(s);
            GLES30.glBindFramebuffer(GLES30.GL_FRAMEBUFFER, 0);
            GLES30.glViewport(0, 0, surfaceWidth, surfaceHeight);
            GLES30.glClear(GLES30.GL_COLOR_BUFFER_BIT | GLES30.GL_DEPTH_BUFFER_BIT);
            GLES30.glUseProgram(litProgram);
            setLitUniforms(s, eyeX, eyeY, eyeZ);
            for (Mesh mesh : meshes) drawLitMesh(mesh);
            for (BlenderHouseMesh mesh : blenderHouseMeshes) drawBlenderHouse(mesh);
            drawPlayer(s, false);
            } catch (Throwable error) {
                failed = true;
                ready = false;
                Log.e(TAG, "OpenGL frame failed; Canvas fallback will be used", error);
            }
        }

        private void updateSun(float hours) {
            float solarPhase = (hours - 6f) * ((float)Math.PI / 12f);
            float elevation = (float)Math.sin(solarPhase);
            float azimuth = (hours - 12f) * ((float)Math.PI / 12f);
            float horizontal = (float)Math.sqrt(Math.max(0f, 1f - elevation * elevation));
            float x = (float)Math.cos(azimuth) * horizontal;
            float z = (float)Math.sin(azimuth) * horizontal;
            float y = Math.max(0.02f, elevation);
            float length = (float)Math.sqrt(x*x + y*y + z*z);
            sunDirection[0] = x / length; sunDirection[1] = y / length; sunDirection[2] = z / length;
        }

        private void updateLamps() {
            for (int i = 0; i < 8; i++) {
                lampPositions[i*3] = LAMP_X[i];
                lampPositions[i*3+1] = LAMP_H[i] - 0.12f;
                lampPositions[i*3+2] = LAMP_Z[i];
                lampColors[i*3] = 1.0f;
                lampColors[i*3+1] = 0.57f;
                lampColors[i*3+2] = 0.28f;
                lampRadii[i] = 7.0f;
            }
        }

        private void renderShadowMap(GameState s) {
            GLES30.glBindFramebuffer(GLES30.GL_FRAMEBUFFER, shadowFramebuffer);
            GLES30.glViewport(0, 0, SHADOW_SIZE, SHADOW_SIZE);
            GLES30.glClear(GLES30.GL_DEPTH_BUFFER_BIT);
            GLES30.glEnable(GLES30.GL_DEPTH_TEST);
            GLES30.glUseProgram(shadowProgram);
            int lightVpLoc = GLES30.glGetUniformLocation(shadowProgram, "uLightVP");
            GLES30.glUniformMatrix4fv(lightVpLoc, 1, false, lightViewProjection, 0);
            for (Mesh mesh : meshes) drawShadowMesh(mesh);
            for (BlenderHouseMesh mesh : blenderHouseMeshes) drawBlenderHouseShadow(mesh);
            drawPlayer(s, true);
        }

        private void setLitUniforms(GameState s, float eyeX, float eyeY, float eyeZ) {
            GLES30.glUniformMatrix4fv(GLES30.glGetUniformLocation(litProgram,"uViewProjection"),
                    1,false,viewProjection,0);
            GLES30.glUniformMatrix4fv(GLES30.glGetUniformLocation(litProgram,"uLightVP"),
                    1,false,lightViewProjection,0);
            GLES30.glUniform3f(GLES30.glGetUniformLocation(litProgram,"uSunDirection"),
                    sunDirection[0],sunDirection[1],sunDirection[2]);
            float daylight = smoothstep(-0.16f, 0.22f,
                    (float)Math.sin((s.gameHours - 6f) * Math.PI / 12f));
            float night = 1f - daylight;
            GLES30.glUniform1f(GLES30.glGetUniformLocation(litProgram,"uDaylight"),daylight);
            GLES30.glUniform3f(GLES30.glGetUniformLocation(litProgram,"uSunColor"),
                    1.0f, 0.88f + daylight*0.08f, 0.70f + daylight*0.30f);
            GLES30.glUniform3f(GLES30.glGetUniformLocation(litProgram,"uAmbient"),
                    0.055f + daylight*0.30f, 0.065f + daylight*0.32f,
                    0.095f + daylight*0.29f);
            GLES30.glUniform3f(GLES30.glGetUniformLocation(litProgram,"uFogColor"),
                    0.028f + daylight*0.34f, 0.042f + daylight*0.43f,
                    0.052f + daylight*0.32f);
            GLES30.glUniform3f(GLES30.glGetUniformLocation(litProgram,"uCameraPosition"),eyeX,eyeY,eyeZ);
            GLES30.glUniform1f(GLES30.glGetUniformLocation(litProgram,"uNight"),night);
            GLES30.glUniform3fv(GLES30.glGetUniformLocation(litProgram,"uLampPosition[0]"),8,lampPositions,0);
            GLES30.glUniform3fv(GLES30.glGetUniformLocation(litProgram,"uLampColor[0]"),8,lampColors,0);
            GLES30.glUniform1fv(GLES30.glGetUniformLocation(litProgram,"uLampRadius[0]"),8,lampRadii,0);
            GLES30.glUniform1i(GLES30.glGetUniformLocation(litProgram,"uLampCount"),8);
            float angle = (s.flashlightAimStep - 1f) * ((float)Math.PI / 4f);
            float dx = (float)Math.sin(angle), dz = -(float)Math.cos(angle);
            GLES30.glUniform3f(GLES30.glGetUniformLocation(litProgram,"uFlashPosition"),
                    s.playerX + dx*0.18f, 1.30f, s.playerZ + dz*0.18f);
            GLES30.glUniform3f(GLES30.glGetUniformLocation(litProgram,"uFlashDirection"),
                    dx, -0.12f, dz);
            GLES30.glUniform1i(GLES30.glGetUniformLocation(litProgram,"uFlashEnabled"),
                    s.flashlightOn && night > 0.05f ? 1 : 0);
            GLES30.glUniform1f(GLES30.glGetUniformLocation(litProgram,"uShadowTexel"),
                    1f / SHADOW_SIZE);
            GLES30.glUniform1i(GLES30.glGetUniformLocation(litProgram,"uShadowEnabled"),
                    shadowAvailable ? 1 : 0);
            GLES30.glUniform1i(GLES30.glGetUniformLocation(litProgram,"uTexture"),0);
            GLES30.glUniform1i(GLES30.glGetUniformLocation(litProgram,"uShadowMap"),1);
            GLES30.glActiveTexture(GLES30.GL_TEXTURE1);
            GLES30.glBindTexture(GLES30.GL_TEXTURE_2D,shadowTexture);
            GLES30.glActiveTexture(GLES30.GL_TEXTURE0);
        }

        private void drawLitMesh(Mesh mesh) {
            GLES30.glActiveTexture(GLES30.GL_TEXTURE0);
            GLES30.glBindTexture(GLES30.GL_TEXTURE_2D,textures[mesh.material]);
            GLES30.glUniformMatrix4fv(GLES30.glGetUniformLocation(litProgram,"uModel"),1,false,IDENTITY,0);
            GLES30.glUniform3f(GLES30.glGetUniformLocation(litProgram,"uTint"),
                    channel(MATERIAL_TINT[mesh.material],16),
                    channel(MATERIAL_TINT[mesh.material],8),
                    channel(MATERIAL_TINT[mesh.material],0));
            if (mesh.material == MAT_GLASS || mesh.material == MAT_METAL) {
                float e = mesh.material == MAT_GLASS ? 0.55f : 0.025f;
                GLES30.glUniform3f(GLES30.glGetUniformLocation(litProgram,"uEmissive"),
                        e, e*0.62f, e*0.30f);
            } else {
                GLES30.glUniform3f(GLES30.glGetUniformLocation(litProgram,"uEmissive"),0f,0f,0f);
            }
            bindMesh(mesh);
            GLES30.glDrawElements(GLES30.GL_TRIANGLES,mesh.indexCount,GLES30.GL_UNSIGNED_INT,0);
        }

        private void drawShadowMesh(Mesh mesh) {
            GLES30.glBindBuffer(GLES30.GL_ARRAY_BUFFER,mesh.vertexBuffer);
            GLES30.glEnableVertexAttribArray(0);
            GLES30.glVertexAttribPointer(0,3,GLES30.GL_FLOAT,false,32,0);
            GLES30.glBindBuffer(GLES30.GL_ELEMENT_ARRAY_BUFFER,mesh.indexBuffer);
            GLES30.glUniformMatrix4fv(GLES30.glGetUniformLocation(shadowProgram,"uModel"),1,false,IDENTITY,0);
            GLES30.glDrawElements(GLES30.GL_TRIANGLES,mesh.indexCount,GLES30.GL_UNSIGNED_INT,0);
        }

        private void bindMesh(Mesh mesh) {
            GLES30.glBindBuffer(GLES30.GL_ARRAY_BUFFER,mesh.vertexBuffer);
            GLES30.glEnableVertexAttribArray(0);
            GLES30.glVertexAttribPointer(0,3,GLES30.GL_FLOAT,false,32,0);
            GLES30.glEnableVertexAttribArray(1);
            GLES30.glVertexAttribPointer(1,3,GLES30.GL_FLOAT,false,32,12);
            GLES30.glEnableVertexAttribArray(2);
            GLES30.glVertexAttribPointer(2,2,GLES30.GL_FLOAT,false,32,24);
            GLES30.glBindBuffer(GLES30.GL_ELEMENT_ARRAY_BUFFER,mesh.indexBuffer);
        }

        private void drawPlayer(GameState s, boolean shadowPass) {
            float phase = s.animationFrame * (float)(Math.PI * 2.0 / 24.0);
            float stride = s.moving ? (float)Math.sin(phase) * (s.running ? 0.72f : 0.38f) : 0.025f*(float)Math.sin(elapsedSeconds);
            float yaw = -((s.headingStep - 1f) * 45f);
            drawPart(cubeMesh, MAT_WOOD, s.playerX,0.92f,s.playerZ, yaw,0f,0.42f,0.82f,0.28f,shadowPass,0.86f,0.16f,0.10f);
            drawPart(sphereMesh, MAT_STONE, s.playerX,1.52f,s.playerZ, yaw,0f,0.19f,0.22f,0.19f,shadowPass,0.92f,0.70f,0.48f);
            drawPart(cubeMesh, MAT_METAL, s.playerX-0.29f,1.02f+stride*0.16f,s.playerZ,
                    yaw, stride*18f,0.11f,0.54f,0.13f,shadowPass,0.10f,0.20f,0.25f);
            drawPart(cubeMesh, MAT_METAL, s.playerX+0.29f,1.02f-stride*0.16f,s.playerZ,
                    yaw, -stride*18f,0.11f,0.54f,0.13f,shadowPass,0.10f,0.20f,0.25f);
            drawPart(cubeMesh, MAT_WOOD, s.playerX-0.14f,0.30f,s.playerZ,
                    yaw, -stride*32f,0.12f,0.58f,0.16f,shadowPass,0.18f,0.16f,0.14f);
            drawPart(cubeMesh, MAT_WOOD, s.playerX+0.14f,0.30f,s.playerZ,
                    yaw, stride*32f,0.12f,0.58f,0.16f,shadowPass,0.18f,0.16f,0.14f);
        }

        private void drawPart(Mesh mesh, int material, float x,float y,float z,
                              float yaw,float pitch,float sx,float sy,float sz,
                              boolean shadowPass,float r,float g,float b) {
            Matrix.setIdentityM(model,0);
            Matrix.translateM(model,0,x,y,z);
            Matrix.rotateM(model,0,yaw,0f,1f,0f);
            Matrix.rotateM(model,0,pitch,1f,0f,0f);
            Matrix.scaleM(model,0,sx,sy,sz);
            if (shadowPass) {
                int loc=GLES30.glGetUniformLocation(shadowProgram,"uModel");
                GLES30.glUniformMatrix4fv(loc,1,false,model,0);
                GLES30.glBindBuffer(GLES30.GL_ARRAY_BUFFER,mesh.vertexBuffer);
                GLES30.glEnableVertexAttribArray(0);
                GLES30.glVertexAttribPointer(0,3,GLES30.GL_FLOAT,false,32,0);
                GLES30.glBindBuffer(GLES30.GL_ELEMENT_ARRAY_BUFFER,mesh.indexBuffer);
                GLES30.glDrawElements(GLES30.GL_TRIANGLES,mesh.indexCount,GLES30.GL_UNSIGNED_INT,0);
            } else {
                GLES30.glUniformMatrix4fv(GLES30.glGetUniformLocation(litProgram,"uModel"),1,false,model,0);
                GLES30.glActiveTexture(GLES30.GL_TEXTURE0);
                GLES30.glBindTexture(GLES30.GL_TEXTURE_2D,textures[material]);
                GLES30.glUniform3f(GLES30.glGetUniformLocation(litProgram,"uTint"),r,g,b);
                GLES30.glUniform3f(GLES30.glGetUniformLocation(litProgram,"uEmissive"),0f,0f,0f);
                bindMesh(mesh);
                GLES30.glDrawElements(GLES30.GL_TRIANGLES,mesh.indexCount,GLES30.GL_UNSIGNED_INT,0);
            }
        }

        private void buildWorld() {
            for (int i=0;i<MAT_COUNT;i++) builders[i]=new Builder();
            addQuad(MAT_GRASS,point(-55,0,-55),point(-55,0,55),point(55,0,55),point(55,0,-55),
                    new float[]{0f,1f,0f},55f,55f);
            // Dirt/cobblestone roads are actual ground meshes, not screen-space tiles.
            addGroundRect(MAT_ROAD,-42f,-1.55f,42f,1.55f,42f,3f);
            addGroundRect(MAT_ROAD,-1.55f,-42f,1.55f,42f,3f,42f);
            addGroundRect(MAT_ROAD,-13.5f,-14.3f,13.5f,-11.7f,27f,2.6f);
            addGroundRect(MAT_ROAD,-13.5f,11.7f,13.5f,14.3f,27f,2.6f);
            if (!loadBlenderHouses()) {
                Log.w(TAG, "Blender house asset unavailable; using original procedural houses");
                for (int i=0;i<HOUSE_X.length;i++) addHouse(i);
            }
            addVegetation();
            addStreetLamps();
            addRocks();
            for (int i=0;i<MAT_COUNT;i++) {
                Mesh mesh=uploadMesh(i,builders[i]);
                if(mesh!=null) meshes.add(mesh);
            }
            cubeMesh=uploadMesh(MAT_METAL,createCubeBuilder());
            sphereMesh=uploadMesh(MAT_STONE,createSphereBuilder());
        }

        private boolean loadBlenderHouses() {
            try {
                ByteArrayOutputStream encodedOut = new ByteArrayOutputStream();
                for (int part = 0; part < 3; part++) {
                    String assetPath = "models/blender_houses_instances_" +
                            String.format(java.util.Locale.ROOT, "%02d", part) + ".b64";
                    try (InputStream in = context.getAssets().open(assetPath)) {
                        byte[] chunk = new byte[4096];
                        int read;
                        while ((read = in.read(chunk)) != -1) encodedOut.write(chunk, 0, read);
                    }
                }
                byte[] compressed = Base64.decode(encodedOut.toByteArray(), Base64.DEFAULT);
                ByteArrayOutputStream rawOut = new ByteArrayOutputStream();
                try (GZIPInputStream in = new GZIPInputStream(new ByteArrayInputStream(compressed))) {
                    byte[] chunk = new byte[4096];
                    int read;
                    while ((read = in.read(chunk)) != -1) rawOut.write(chunk, 0, read);
                }
                ByteBuffer data = ByteBuffer.wrap(rawOut.toByteArray()).order(ByteOrder.LITTLE_ENDIAN);
                if (data.remaining() < 8 || data.getInt() != 0x314d4849) {
                    throw new IllegalStateException("Invalid Blender house instance header");
                }
                int count = data.getShort() & 65535;
                int scale = data.getShort() & 65535;
                if (count != 336 || scale != 1000 || data.remaining() != count * 28) {
                    throw new IllegalStateException("Invalid Blender house instance payload: count=" +
                            count + " remaining=" + data.remaining());
                }
                java.util.HashMap<Integer, Builder> batches = new java.util.HashMap<>();
                java.util.HashMap<Integer, float[]> colors = new java.util.HashMap<>();
                Builder sphereTemplate = createSphereBuilder();
                for (int record = 0; record < count; record++) {
                    int kind = data.get() & 255;
                    int redByte = data.get() & 255;
                    int greenByte = data.get() & 255;
                    int blueByte = data.get() & 255;
                    int key = (redByte << 16) | (greenByte << 8) | blueByte;
                    Builder batch = batches.get(key);
                    if (batch == null) {
                        batch = new Builder();
                        batches.put(key, batch);
                        colors.put(key, new float[]{redByte / 255f, greenByte / 255f, blueByte / 255f});
                    }
                    P center = new P(data.getShort() / (float)scale,
                            data.getShort() / (float)scale, data.getShort() / (float)scale);
                    P axisX = new P(data.getShort() / (float)scale,
                            data.getShort() / (float)scale, data.getShort() / (float)scale);
                    P axisY = new P(data.getShort() / (float)scale,
                            data.getShort() / (float)scale, data.getShort() / (float)scale);
                    P axisZ = new P(data.getShort() / (float)scale,
                            data.getShort() / (float)scale, data.getShort() / (float)scale);
                    if (kind == 0) {
                        appendBlenderBox(batch, center, axisX, axisY, axisZ);
                    } else if (kind == 1) {
                        appendBlenderSphere(batch, sphereTemplate, center, axisX, axisY, axisZ);
                    } else {
                        throw new IllegalStateException("Unknown Blender house primitive type: " + kind);
                    }
                }
                for (java.util.Map.Entry<Integer, Builder> entry : batches.entrySet()) {
                    Builder batch = entry.getValue();
                    if (batch.vertices.isEmpty() || batch.indices.isEmpty()) continue;
                    float[] vertices = new float[batch.vertices.size()];
                    for (int i = 0; i < vertices.length; i++) vertices[i] = batch.vertices.get(i);
                    int[] indices = new int[batch.indices.size()];
                    for (int i = 0; i < indices.length; i++) indices[i] = batch.indices.get(i);
                    float[] color = colors.get(entry.getKey());
                    blenderHouseMeshes.add(uploadBlenderHouseMesh(vertices, indices,
                            color[0], color[1], color[2]));
                }
                if (data.hasRemaining() || blenderHouseMeshes.isEmpty()) {
                    throw new IllegalStateException("Blender house instance data was not fully consumed");
                }
                Log.i(TAG, "Loaded Blender house models: instances=" + count +
                        " materialGroups=" + blenderHouseMeshes.size());
                return true;
            } catch (Throwable error) {
                blenderHouseMeshes.clear();
                Log.e(TAG, "Could not load Blender house models", error);
                return false;
            }
        }

        private void appendBlenderBox(Builder out, P c, P x, P y, P z) {
            P p000 = combine(c,x,-1,y,-1,z,-1);
            P p100 = combine(c,x, 1,y,-1,z,-1);
            P p110 = combine(c,x, 1,y, 1,z,-1);
            P p010 = combine(c,x,-1,y, 1,z,-1);
            P p001 = combine(c,x,-1,y,-1,z, 1);
            P p101 = combine(c,x, 1,y,-1,z, 1);
            P p111 = combine(c,x, 1,y, 1,z, 1);
            P p011 = combine(c,x,-1,y, 1,z, 1);
            float det = dot(x, cross(y,z));
            float sign = det < 0f ? -1f : 1f;
            P nx = scale(cross(y,z), sign);
            P ny = scale(cross(z,x), sign);
            P nz = scale(cross(x,y), sign);
            appendBlenderQuad(out,p100,p110,p111,p101,nx,sign);
            appendBlenderQuad(out,p000,p001,p011,p010,scale(nx,-1f),sign);
            appendBlenderQuad(out,p011,p111,p110,p010,ny,sign);
            appendBlenderQuad(out,p000,p100,p101,p001,scale(ny,-1f),sign);
            appendBlenderQuad(out,p001,p101,p111,p011,nz,sign);
            appendBlenderQuad(out,p000,p010,p110,p100,scale(nz,-1f),sign);
        }

        private void appendBlenderQuad(Builder out, P a, P b, P c, P d,
                                       P normalVector, float orientation) {
            float[] normal = normalize(new float[]{normalVector.x,normalVector.y,normalVector.z});
            if (orientation < 0f) {
                P swap = b; b = d; d = swap;
            }
            out.vertex(a,normal,0f,0f);
            out.vertex(b,normal,1f,0f);
            out.vertex(c,normal,1f,1f);
            out.vertex(a,normal,0f,0f);
            out.vertex(c,normal,1f,1f);
            out.vertex(d,normal,0f,1f);
        }

        private void appendBlenderSphere(Builder out, Builder sphere, P center,
                                         P axisX, P axisY, P axisZ) {
            float det = dot(axisX,cross(axisY,axisZ));
            if (Math.abs(det) < 0.0000001f) return;
            P nx = scale(cross(axisY,axisZ),1f/det);
            P ny = scale(cross(axisZ,axisX),1f/det);
            P nz = scale(cross(axisX,axisY),1f/det);
            for (int i=0;i<sphere.vertices.size();i+=8) {
                float px=sphere.vertices.get(i), py=sphere.vertices.get(i+1), pz=sphere.vertices.get(i+2);
                float vx=sphere.vertices.get(i+3), vy=sphere.vertices.get(i+4), vz=sphere.vertices.get(i+5);
                P position=combine(center,axisX,px,axisY,py,axisZ,pz);
                P normal=combine(new P(0f,0f,0f),nx,vx,ny,vy,nz,vz);
                float[] nn=normalize(new float[]{normal.x,normal.y,normal.z});
                out.vertex(position,nn,sphere.vertices.get(i+6),sphere.vertices.get(i+7));
            }
        }

        private static P combine(P center, P x, float sx, P y, float sy, P z, float sz) {
            return new P(center.x+x.x*sx+y.x*sy+z.x*sz,
                    center.y+x.y*sx+y.y*sy+z.y*sz,
                    center.z+x.z*sx+y.z*sy+z.z*sz);
        }
        private static P cross(P a,P b) {
            return new P(a.y*b.z-a.z*b.y,a.z*b.x-a.x*b.z,a.x*b.y-a.y*b.x);
        }
        private static float dot(P a,P b) { return a.x*b.x+a.y*b.y+a.z*b.z; }
        private static P scale(P a,float v) { return new P(a.x*v,a.y*v,a.z*v); }

        private BlenderHouseMesh uploadBlenderHouseMesh(float[] vertices, int[] indices,
                                                          float red, float green, float blue) {
            int[] ids = new int[2];
            GLES30.glGenBuffers(2, ids, 0);
            FloatBuffer vb = ByteBuffer.allocateDirect(vertices.length * 4)
                    .order(ByteOrder.nativeOrder()).asFloatBuffer();
            vb.put(vertices).position(0);
            GLES30.glBindBuffer(GLES30.GL_ARRAY_BUFFER, ids[0]);
            GLES30.glBufferData(GLES30.GL_ARRAY_BUFFER, vertices.length * 4, vb, GLES30.GL_STATIC_DRAW);
            IntBuffer ib = ByteBuffer.allocateDirect(indices.length * 4)
                    .order(ByteOrder.nativeOrder()).asIntBuffer();
            ib.put(indices).position(0);
            GLES30.glBindBuffer(GLES30.GL_ELEMENT_ARRAY_BUFFER, ids[1]);
            GLES30.glBufferData(GLES30.GL_ELEMENT_ARRAY_BUFFER, indices.length * 4, ib, GLES30.GL_STATIC_DRAW);
            return new BlenderHouseMesh(ids[0], ids[1], indices.length, red, green, blue);
        }

        private void createHouseWhiteTexture() {
            int[] ids = new int[1];
            GLES30.glGenTextures(1, ids, 0);
            houseWhiteTexture = ids[0];
            GLES30.glBindTexture(GLES30.GL_TEXTURE_2D, houseWhiteTexture);
            GLES30.glTexParameteri(GLES30.GL_TEXTURE_2D, GLES30.GL_TEXTURE_MIN_FILTER, GLES30.GL_LINEAR);
            GLES30.glTexParameteri(GLES30.GL_TEXTURE_2D, GLES30.GL_TEXTURE_MAG_FILTER, GLES30.GL_LINEAR);
            ByteBuffer pixel = ByteBuffer.allocateDirect(4).order(ByteOrder.nativeOrder());
            pixel.put((byte)255).put((byte)255).put((byte)255).put((byte)255).position(0);
            GLES30.glTexImage2D(GLES30.GL_TEXTURE_2D, 0, GLES30.GL_RGBA, 1, 1, 0,
                    GLES30.GL_RGBA, GLES30.GL_UNSIGNED_BYTE, pixel);
        }

        private void drawBlenderHouse(BlenderHouseMesh mesh) {
            GLES30.glUniformMatrix4fv(GLES30.glGetUniformLocation(litProgram, "uModel"), 1, false, IDENTITY, 0);
            GLES30.glActiveTexture(GLES30.GL_TEXTURE0);
            GLES30.glBindTexture(GLES30.GL_TEXTURE_2D, houseWhiteTexture);
            GLES30.glUniform3f(GLES30.glGetUniformLocation(litProgram, "uTint"),
                    mesh.red, mesh.green, mesh.blue);
            GLES30.glUniform3f(GLES30.glGetUniformLocation(litProgram, "uEmissive"), 0f, 0f, 0f);
            GLES30.glBindBuffer(GLES30.GL_ARRAY_BUFFER, mesh.vertexBuffer);
            GLES30.glEnableVertexAttribArray(0);
            GLES30.glVertexAttribPointer(0, 3, GLES30.GL_FLOAT, false, 32, 0);
            GLES30.glEnableVertexAttribArray(1);
            GLES30.glVertexAttribPointer(1, 3, GLES30.GL_FLOAT, false, 32, 12);
            GLES30.glEnableVertexAttribArray(2);
            GLES30.glVertexAttribPointer(2, 2, GLES30.GL_FLOAT, false, 32, 24);
            GLES30.glBindBuffer(GLES30.GL_ELEMENT_ARRAY_BUFFER, mesh.indexBuffer);
            GLES30.glDrawElements(GLES30.GL_TRIANGLES, mesh.indexCount, GLES30.GL_UNSIGNED_INT, 0);
        }

        private void drawBlenderHouseShadow(BlenderHouseMesh mesh) {
            GLES30.glUniformMatrix4fv(GLES30.glGetUniformLocation(shadowProgram, "uModel"), 1, false, IDENTITY, 0);
            GLES30.glBindBuffer(GLES30.GL_ARRAY_BUFFER, mesh.vertexBuffer);
            GLES30.glEnableVertexAttribArray(0);
            GLES30.glVertexAttribPointer(0, 3, GLES30.GL_FLOAT, false, 32, 0);
            GLES30.glBindBuffer(GLES30.GL_ELEMENT_ARRAY_BUFFER, mesh.indexBuffer);
            GLES30.glDrawElements(GLES30.GL_TRIANGLES, mesh.indexCount, GLES30.GL_UNSIGNED_INT, 0);
        }

        private void addHouse(int index) {
            float x=HOUSE_X[index], z=HOUSE_Z[index], width=HOUSE_W[index], depth=HOUSE_D[index];
            float rot=HOUSE_ROT[index], h=1.55f*HOUSE_HEIGHT[index];
            float roofH=(0.50f + (index%3)*0.13f)*HOUSE_HEIGHT[index];
            int style=HOUSE_STYLE[index];
            int wallMat=style==1?MAT_BRICK:MAT_PLASTER;
            float hw=width*0.5f, hd=depth*0.5f, over=0.22f+(index%3)*0.05f;
            // Four vertical walls; each receives a correct world-space normal.
            addWall(index, -hw,hw,-hd,-hd, h, wallMat, rot, x,z);
            addWall(index, -hw,hw,hd,hd, h, wallMat, rot, x,z);
            addWall(index, -hw,-hw,-hd,hd, h, wallMat, rot, x,z);
            addWall(index, hw,hw,hd,-hd, h, wallMat, rot, x,z);
            // Timber corner posts and foundations give each house real thickness.
            addOrientedBox(MAT_STONE,x,z,rot,width+0.18f,0.26f,depth+0.18f,0.02f);
            // Front entrance, door panels, frame and handle.
            addFrontPanel(index,0f,0.90f,1.54f,0.86f, h, rot,x,z,MAT_WOOD);
            addFrontPanel(index,-0.34f,1.31f,0.25f,0.42f,h,rot,x,z,MAT_GLASS);
            addFrontPanel(index,0.34f,1.31f,0.25f,0.42f,h,rot,x,z,MAT_GLASS);
            addFrontPanel(index,-width*0.29f,1.31f,0.52f,0.48f,h,rot,x,z,MAT_GLASS);
            addFrontPanel(index,width*0.29f,1.31f,0.52f,0.48f,h,rot,x,z,MAT_GLASS);
            addBackPanel(index,-width*0.27f,1.28f,0.58f,0.50f,rot,x,z,MAT_GLASS);
            addBackPanel(index,width*0.27f,1.28f,0.58f,0.50f,rot,x,z,MAT_GLASS);
            addSidePanel(index,-1,-depth*0.22f,1.27f,0.58f,0.50f,rot,x,z,MAT_GLASS);
            addSidePanel(index,-1,depth*0.22f,1.27f,0.58f,0.50f,rot,x,z,MAT_GLASS);
            addSidePanel(index,1,-depth*0.22f,1.27f,0.58f,0.50f,rot,x,z,MAT_GLASS);
            addSidePanel(index,1,depth*0.22f,1.27f,0.58f,0.50f,rot,x,z,MAT_GLASS);
            // Gable triangles at both short ends.
            P f1=wp(x,z,rot,-hw,h,-hd), f2=wp(x,z,rot,hw,h,-hd), fr=wp(x,z,rot,0f,h+roofH,-hd);
            P b1=wp(x,z,rot,hw,h,hd), b2=wp(x,z,rot,-hw,h,hd), br=wp(x,z,rot,0f,h+roofH,hd);
            addTriangle(MAT_PLASTER,f1,f2,fr,normal(rot,0f,-1f),width,roofH);
            addTriangle(MAT_PLASTER,b1,b2,br,normal(rot,0f,1f),width,roofH);
            // Two pitched roof planes. Their normals feed per-pixel sun and lamp lighting.
            P r1=wp(x,z,rot,-hw-over,h,-hd-over);
            P r2=wp(x,z,rot,hw+over,h,-hd-over);
            P r3=wp(x,z,rot,hw+over,h,hd+over);
            P r4=wp(x,z,rot,-hw-over,h,hd+over);
            P ridgeL=wp(x,z,rot,-hw-over,h+roofH,0f);
            P ridgeR=wp(x,z,rot,hw+over,h+roofH,0f);
            addQuadAuto(MAT_ROOF,r1,ridgeL,ridgeR,r2,1f,1.4f);
            addQuadAuto(MAT_ROOF,ridgeL,r4,r3,ridgeR,1f,1.4f);
            // Roof trim and a chimney on selected houses.
            addBeam(MAT_WOOD,ridgeL,ridgeR,0.07f);
            if (index%3==0) {
                P chimney=wp(x,z,rot,-hw*0.42f,h+roofH*0.25f,-hd*0.15f);
                addOrientedBox(MAT_BRICK,chimney.x,chimney.z,rot,0.30f,0.95f,0.30f,chimney.y);
            }
            // A small porch canopy on some buildings breaks the repeated silhouette.
            if (index%4==1 || index%4==3) {
                P awn=wp(x,z,rot,0f,h*0.72f,-hd-0.62f);
                addOrientedBox(MAT_ROOF,awn.x,awn.z,rot,width*0.53f,0.10f,0.82f,awn.y);
                for(int post=-1;post<=1;post+=2) {
                    P p=wp(x,z,rot,post*width*0.22f,0.85f,-hd-0.90f);
                    addCylinder(MAT_WOOD,p.x,p.y,p.z,0.045f,0.85f,8);
                }
            }
        }

        private void addWall(int index,float a,float b,float c,float d,float h,
                             int material,float rot,float x,float z) {
            if (index>=0) {
                // Determine which local axis the edge follows from its endpoints.
                if (Math.abs(c-d)<0.0001f) {
                    float zz=c;
                    P p1=wp(x,z,rot,a,0,zz), p2=wp(x,z,rot,b,0,zz);
                    P p3=wp(x,z,rot,b,h,zz), p4=wp(x,z,rot,a,h,zz);
                    float sign=zz<0?-1f:1f;
                    addQuad(material,p1,p2,p3,p4,normal(rot,0f,sign),Math.abs(b-a)*0.85f,h*0.75f);
                } else {
                    float xx=a;
                    P p1=wp(x,z,rot,xx,0,c), p2=wp(x,z,rot,xx,0,d);
                    P p3=wp(x,z,rot,xx,h,d), p4=wp(x,z,rot,xx,h,c);
                    float sign=xx<0?-1f:1f;
                    addQuad(material,p1,p2,p3,p4,normal(rot,sign,0f),Math.abs(d-c)*0.85f,h*0.75f);
                }
            }
        }

        private void addFrontPanel(int index,float centerX,float centerY,float panelW,float panelH,
                                   float wallH,float rot,float x,float z,int material) {
            float hd=HOUSE_D[index]*0.5f;
            float y0=Math.max(0.03f,centerY-panelH*0.5f), y1=centerY+panelH*0.5f;
            P a=wp(x,z,rot,centerX-panelW*0.5f,y0,-hd-0.035f);
            P b=wp(x,z,rot,centerX+panelW*0.5f,y0,-hd-0.035f);
            P c=wp(x,z,rot,centerX+panelW*0.5f,y1,-hd-0.035f);
            P d=wp(x,z,rot,centerX-panelW*0.5f,y1,-hd-0.035f);
            addQuad(material,a,b,c,d,normal(rot,0f,-1f),panelW,panelH);
        }

        private void addBackPanel(int index,float centerX,float centerY,float panelW,float panelH,
                                  float rot,float x,float z,int material) {
            float hd=HOUSE_D[index]*0.5f;
            float y0=Math.max(0.03f,centerY-panelH*0.5f), y1=centerY+panelH*0.5f;
            P a=wp(x,z,rot,centerX-panelW*0.5f,y0,hd+0.035f);
            P b=wp(x,z,rot,centerX+panelW*0.5f,y0,hd+0.035f);
            P c=wp(x,z,rot,centerX+panelW*0.5f,y1,hd+0.035f);
            P d=wp(x,z,rot,centerX-panelW*0.5f,y1,hd+0.035f);
            addQuad(material,a,b,c,d,normal(rot,0f,1f),panelW,panelH);
        }

        private void addSidePanel(int index,int side,float along,float centerY,
                                  float panelW,float panelH,float rot,float x,float z,int material) {
            float hw=HOUSE_W[index]*0.5f;
            float xLocal=side<0?-hw-0.035f:hw+0.035f;
            float y0=Math.max(0.03f,centerY-panelH*0.5f), y1=centerY+panelH*0.5f;
            P a=wp(x,z,rot,xLocal,y0,along-panelW*0.5f);
            P b=wp(x,z,rot,xLocal,y0,along+panelW*0.5f);
            P c=wp(x,z,rot,xLocal,y1,along+panelW*0.5f);
            P d=wp(x,z,rot,xLocal,y1,along-panelW*0.5f);
            addQuad(material,a,b,c,d,normal(rot,side,0f),panelW,panelH);
        }

        private void addOrientedBox(int material,float x,float z,float rotation,
                                    float width,float height,float depth,float baseY) {
            float hw=width*0.5f, hd=depth*0.5f;
            P p000=wp(x,z,rotation,-hw,baseY,-hd), p100=wp(x,z,rotation,hw,baseY,-hd);
            P p110=wp(x,z,rotation,hw,baseY,hd), p010=wp(x,z,rotation,-hw,baseY,hd);
            P p001=wp(x,z,rotation,-hw,baseY+height,-hd), p101=wp(x,z,rotation,hw,baseY+height,-hd);
            P p111=wp(x,z,rotation,hw,baseY+height,hd), p011=wp(x,z,rotation,-hw,baseY+height,hd);
            // Explicit outward normals prevent inward-lit box faces under the
            // per-fragment lighting model, including rotated buildings and props.
            addQuad(material,p000,p100,p110,p010,new float[]{0f,-1f,0f},1f,1f);
            addQuad(material,p001,p011,p111,p101,new float[]{0f,1f,0f},1f,1f);
            addQuad(material,p000,p001,p101,p100,normal(rotation,0f,-1f),1f,height);
            addQuad(material,p100,p101,p111,p110,normal(rotation,1f,0f),1f,height);
            addQuad(material,p110,p111,p011,p010,normal(rotation,0f,1f),1f,height);
            addQuad(material,p010,p011,p001,p000,normal(rotation,-1f,0f),1f,height);
        }

        private void addStreetLamps() {
            for(int i=0;i<LAMP_X.length;i++) {
                float x=LAMP_X[i],z=LAMP_Z[i],h=LAMP_H[i];
                addCylinder(MAT_METAL,x,0f,z,0.065f,h,10);
                addOrientedBox(MAT_METAL,x,z,0f,0.42f,0.10f,0.42f,0f);
                addBeam(MAT_METAL,point(x, h-0.04f,z),point(x+0.34f,h+0.02f,z),0.045f);
                addOrientedBox(MAT_GLASS,x+0.34f,z,0f,0.23f,0.30f,0.23f,h-0.18f);
                addOrientedBox(MAT_METAL,x+0.34f,z,0f,0.30f,0.05f,0.30f,h+0.13f);
                addOrientedBox(MAT_METAL,x+0.34f,z,0f,0.28f,0.04f,0.28f,h-0.20f);
            }
        }

        private void addVegetation() {
            for(int x=-34;x<=34;x+=3) for(int z=-34;z<=34;z+=3) {
                int hash=hash(x,z);
                if (Math.floorMod(hash,5)!=0) continue;
                float ox=unit(hash*31+17)*0.8f, oz=unit(hash*13-29)*0.8f;
                float px=x+ox,pz=z+oz;
                if (isPath(px,pz) || nearHouse(px,pz,2.0f)) continue;
                float trunk=0.10f+unit(hash+41)*0.05f;
                float treeH=2.2f+unit(hash-71)*1.4f;
                addCylinder(MAT_WOOD,px,0f,pz,trunk,treeH*0.48f,7);
                for(int tier=0;tier<3;tier++) {
                    float base=treeH*0.26f+tier*treeH*0.22f;
                    float radius=0.78f-tier*0.16f+unit(hash+tier)*0.12f;
                    addCone(MAT_LEAVES,px,base,pz,radius,treeH*0.60f,8);
                }
            }
        }

        private void addRocks() {
            for(int x=-30;x<=30;x+=4) for(int z=-30;z<=30;z+=4) {
                int h=hash(x*3+11,z*7-17);
                if(Math.floorMod(h,11)!=2) continue;
                float px=x+unit(h+3)*1.4f,pz=z+unit(h+9)*1.4f;
                if(isPath(px,pz)||nearHouse(px,pz,1.4f)) continue;
                addLowPolyRock(px,0.0f,pz,0.22f+unit(h)*0.22f);
            }
        }

        private boolean isPath(float x,float z) {
            return Math.abs(z)<=1.7f || Math.abs(x)<=1.7f ||
                    (Math.abs(z+13f)<=1.6f && Math.abs(x)<=13.5f) ||
                    (Math.abs(z-13f)<=1.6f && Math.abs(x)<=13.5f);
        }

        private boolean nearHouse(float x,float z,float padding) {
            for(int i=0;i<HOUSE_X.length;i++) {
                float dx=x-HOUSE_X[i],dz=z-HOUSE_Z[i],c=(float)Math.cos(HOUSE_ROT[i]),s=(float)Math.sin(HOUSE_ROT[i]);
                float lx=dx*c+dz*s,lz=-dx*s+dz*c;
                if(Math.abs(lx)<HOUSE_W[i]*0.5f+padding&&Math.abs(lz)<HOUSE_D[i]*0.5f+padding)return true;
            }
            return false;
        }

        private void addGroundRect(int material,float x0,float z0,float x1,float z1,float u,float v) {
            addQuad(material,point(x0,0.012f,z0),point(x0,0.012f,z1),
                    point(x1,0.012f,z1),point(x1,0.012f,z0),new float[]{0f,1f,0f},u,v);
        }

        private void addCylinder(int material,float x,float y,float z,float radius,float height,int segments) {
            for(int i=0;i<segments;i++) {
                float a=(float)(i*Math.PI*2/segments),b=(float)((i+1)*Math.PI*2/segments);
                P p1=point(x+(float)Math.cos(a)*radius,y,z+(float)Math.sin(a)*radius);
                P p2=point(x+(float)Math.cos(b)*radius,y,z+(float)Math.sin(b)*radius);
                P p3=point(p2.x,y+height,p2.z),p4=point(p1.x,y+height,p1.z);
                float nx=(float)Math.cos((a+b)*0.5f),nz=(float)Math.sin((a+b)*0.5f);
                addQuad(material,p1,p2,p3,p4,new float[]{nx,0f,nz},1f,height);
                addTriangle(material,point(x,y+height,z),p4,p3,new float[]{0f,1f,0f},radius,radius);
                addTriangle(material,point(x,y,z),p2,p1,new float[]{0f,-1f,0f},radius,radius);
            }
        }

        private void addCone(int material,float x,float y,float z,float radius,float height,int segments) {
            P tip=point(x,y+height,z);
            for(int i=0;i<segments;i++) {
                float a=(float)(i*Math.PI*2/segments),b=(float)((i+1)*Math.PI*2/segments);
                P p1=point(x+(float)Math.cos(a)*radius,y,z+(float)Math.sin(a)*radius);
                P p2=point(x+(float)Math.cos(b)*radius,y,z+(float)Math.sin(b)*radius);
                float nx=(float)Math.cos((a+b)*0.5f), nz=(float)Math.sin((a+b)*0.5f);
                addTriangle(material,p1,p2,tip,new float[]{nx,0.45f,nz},1f,1f);
            }
        }

        private void addLowPolyRock(float x,float y,float z,float r) {
            P top=point(x,y+r*1.1f,z);
            P[] ring=new P[7];
            for(int i=0;i<ring.length;i++) {
                float a=(float)(i*Math.PI*2/ring.length);
                ring[i]=point(x+(float)Math.cos(a)*r*(0.72f+0.15f*unit(i*17+(int)(x*13))),
                        y+r*(unit(i*29+(int)(z*17))*0.30f),
                        z+(float)Math.sin(a)*r*(0.72f+0.15f*unit(i*31+(int)(z*7))));
            }
            for(int i=0;i<ring.length;i++) {
                P a=ring[i],b=ring[(i+1)%ring.length];
                addTriangle(MAT_STONE,top,a,b,null,1f,1f);
                addTriangle(MAT_STONE,point(x,y,z),b,a,new float[]{0f,-1f,0f},1f,1f);
            }
        }

        private void addBeam(int material,P a,P b,float radius) {
            float dx=b.x-a.x,dz=b.z-a.z;
            float len=(float)Math.sqrt(dx*dx+dz*dz);
            float yaw=(float)Math.atan2(dz,dx);
            float x=(a.x+b.x)*0.5f,y=(a.y+b.y)*0.5f,z=(a.z+b.z)*0.5f;
            addOrientedBox(material,x,z,yaw,len,radius*2f,radius*2f,y-radius);
        }

        private void addQuadAuto(int material,P a,P b,P c,P d,float u,float v) {
            float[] n=normalFrom(a,b,c);
            addQuad(material,a,b,c,d,n,u,v);
        }

        private void addTriangle(int material,P a,P b,P c,float[] normal,float u,float v) {
            float[] n=normal==null?normalFrom(a,b,c):normalize(normal);
            Builder out=builders[material];
            out.vertex(a,n,0,0);out.vertex(b,n,u,0);out.vertex(c,n,u,v);
        }

        private void addQuad(int material,P a,P b,P c,P d,float[] normal,float u,float v) {
            float[] n=normalize(normal);
            Builder out=builders[material];
            out.vertex(a,n,0,0);out.vertex(b,n,u,0);out.vertex(c,n,u,v);
            out.vertex(a,n,0,0);out.vertex(c,n,u,v);out.vertex(d,n,0,v);
        }

        private P wp(float x,float z,float rot,float lx,float y,float lz) {
            float c=(float)Math.cos(rot),s=(float)Math.sin(rot);
            return point(x+lx*c-lz*s,y,z+lx*s+lz*c);
        }

        private float[] normal(float rotation,float localX,float localZ) {
            return normalize(new float[]{localX*(float)Math.cos(rotation)-localZ*(float)Math.sin(rotation),
                    0f,localX*(float)Math.sin(rotation)+localZ*(float)Math.cos(rotation)});
        }

        private static float[] normalFrom(P a,P b,P c) {
            float ux=b.x-a.x,uy=b.y-a.y,uz=b.z-a.z;
            float vx=c.x-a.x,vy=c.y-a.y,vz=c.z-a.z;
            return normalize(new float[]{uy*vz-uz*vy,uz*vx-ux*vz,ux*vy-uy*vx});
        }

        private static float[] normalize(float[] v) {
            float len=(float)Math.sqrt(v[0]*v[0]+v[1]*v[1]+v[2]*v[2]);
            if(len<0.00001f)return new float[]{0f,1f,0f};
            return new float[]{v[0]/len,v[1]/len,v[2]/len};
        }

        private Builder createCubeBuilder() {
            Builder b=new Builder();
            P p000=point(-0.5f,-0.5f,-0.5f),p100=point(0.5f,-0.5f,-0.5f);
            P p110=point(0.5f,-0.5f,0.5f),p010=point(-0.5f,-0.5f,0.5f);
            P p001=point(-0.5f,0.5f,-0.5f),p101=point(0.5f,0.5f,-0.5f);
            P p111=point(0.5f,0.5f,0.5f),p011=point(-0.5f,0.5f,0.5f);
            quadTo(b,p000,p010,p110,p100,0,-1,0);
            quadTo(b,p001,p101,p111,p011,0,1,0);
            quadTo(b,p000,p100,p101,p001,0,0,-1);
            quadTo(b,p100,p110,p111,p101,1,0,0);
            quadTo(b,p110,p010,p011,p111,0,0,1);
            quadTo(b,p010,p000,p001,p011,-1,0,0);
            return b;
        }

        private Builder createSphereBuilder() {
            Builder b=new Builder();
            int stacks=8,slices=12;
            for(int i=0;i<stacks;i++) {
                float p0=(float)(-Math.PI/2+Math.PI*i/stacks);
                float p1=(float)(-Math.PI/2+Math.PI*(i+1)/stacks);
                for(int j=0;j<slices;j++) {
                    float t0=(float)(2*Math.PI*j/slices),t1=(float)(2*Math.PI*(j+1)/slices);
                    P a=spherePoint(p0,t0),bb=spherePoint(p0,t1),c=spherePoint(p1,t1),d=spherePoint(p1,t0);
                    quadTo(b,a,bb,c,d,0,0,0);
                }
            }
            return b;
        }

        private P spherePoint(float p,float t) {
            return point((float)Math.cos(p)*(float)Math.cos(t),(float)Math.sin(p),
                    (float)Math.cos(p)*(float)Math.sin(t));
        }

        private void quadTo(Builder b,P a,P c,P d,P e,float nx,float ny,float nz) {
            float[] n=(nx==0f&&ny==0f&&nz==0f)?normalFrom(a,c,d):normalize(new float[]{nx,ny,nz});
            b.vertex(a,n,0,0);b.vertex(c,n,1,0);b.vertex(d,n,1,1);
            b.vertex(a,n,0,0);b.vertex(d,n,1,1);b.vertex(e,n,0,1);
        }

        private Mesh uploadMesh(int material,Builder b) {
            if(b.vertices.size()<24)return null;
            float[] verts=new float[b.vertices.size()];
            for(int i=0;i<verts.length;i++)verts[i]=b.vertices.get(i);
            int[] indices=new int[b.indices.size()];
            for(int i=0;i<indices.length;i++)indices[i]=b.indices.get(i);
            int[] ids=new int[2];GLES30.glGenBuffers(2,ids,0);
            FloatBuffer vb=ByteBuffer.allocateDirect(verts.length*4).order(ByteOrder.nativeOrder()).asFloatBuffer();
            vb.put(verts).position(0);
            GLES30.glBindBuffer(GLES30.GL_ARRAY_BUFFER,ids[0]);
            GLES30.glBufferData(GLES30.GL_ARRAY_BUFFER,verts.length*4,vb,GLES30.GL_STATIC_DRAW);
            IntBuffer ib=ByteBuffer.allocateDirect(indices.length*4).order(ByteOrder.nativeOrder()).asIntBuffer();
            ib.put(indices).position(0);
            GLES30.glBindBuffer(GLES30.GL_ELEMENT_ARRAY_BUFFER,ids[1]);
            GLES30.glBufferData(GLES30.GL_ELEMENT_ARRAY_BUFFER,indices.length*4,ib,GLES30.GL_STATIC_DRAW);
            return new Mesh(material,ids[0],ids[1],indices.length);
        }

        private void uploadTextures() {
            GLES30.glGenTextures(MAT_COUNT,textures,0);
            for(int i=0;i<MAT_COUNT;i++) {
                Bitmap bitmap=createTextureBitmap(i);
                GLES30.glBindTexture(GLES30.GL_TEXTURE_2D,textures[i]);
                GLES30.glTexParameteri(GLES30.GL_TEXTURE_2D,GLES30.GL_TEXTURE_WRAP_S,GLES30.GL_REPEAT);
                GLES30.glTexParameteri(GLES30.GL_TEXTURE_2D,GLES30.GL_TEXTURE_WRAP_T,GLES30.GL_REPEAT);
                GLES30.glTexParameteri(GLES30.GL_TEXTURE_2D,GLES30.GL_TEXTURE_MIN_FILTER,GLES30.GL_LINEAR_MIPMAP_LINEAR);
                GLES30.glTexParameteri(GLES30.GL_TEXTURE_2D,GLES30.GL_TEXTURE_MAG_FILTER,GLES30.GL_LINEAR);
                GLUtils.texImage2D(GLES30.GL_TEXTURE_2D,0,bitmap,0);
                GLES30.glGenerateMipmap(GLES30.GL_TEXTURE_2D);
                bitmap.recycle();
            }
        }

        private Bitmap createTextureBitmap(int material) {
            final int size=128;
            int[][] base={{72,110,60},{112,91,65},{190,164,128},{112,73,48},{153,113,83},
                    {100,52,42},{118,119,104},{58,111,51},{55,59,55},{255,190,104}};
            int[] pixels=new int[size*size];
            int seed=material*991+37;
            for(int y=0;y<size;y++)for(int x=0;x<size;x++) {
                seed=seed*1664525+1013904223;
                int noise=((seed>>>24)&31)-15;
                int pattern=0;
                if(material==MAT_ROOF) pattern=((y/12+(x/16))%2==0)?8:-7;
                if(material==MAT_WOOD) pattern=(int)(Math.sin(y*0.38f+x*0.035f)*7f);
                if(material==MAT_BRICK) pattern=(y%20<2||((x+(y/20%2)*24)%48)<2)?-22:0;
                if(material==MAT_ROAD) pattern=(x%24<2||y%24<2)?-15:0;
                if(material==MAT_GRASS) pattern=(Math.floorMod(x*17+y*31,23)==0)?18:0;
                int r=clamp(base[material][0]+noise+pattern),g=clamp(base[material][1]+noise+pattern),b=clamp(base[material][2]+noise+pattern);
                pixels[y*size+x]=Color.rgb(r,g,b);
            }
            Bitmap bitmap=Bitmap.createBitmap(size,size,Bitmap.Config.ARGB_8888);
            bitmap.setPixels(pixels,0,size,0,0,size,size);
            Canvas canvas=new Canvas(bitmap);
            Paint p=new Paint(Paint.ANTI_ALIAS_FLAG);
            if(material==MAT_ROOF) {
                p.setColor(Color.argb(62,36,24,19));p.setStrokeWidth(2f);
                for(int y=0;y<size;y+=16)canvas.drawLine(0,y,size,y,p);
            } else if(material==MAT_GRASS) {
                p.setColor(Color.argb(58,39,75,34));p.setStrokeWidth(1f);
                Random random=new Random(17);
                for(int i=0;i<160;i++){float x=random.nextInt(size),y=random.nextInt(size);canvas.drawLine(x,y,x+2,y-4,p);}
            } else if(material==MAT_WOOD) {
                p.setColor(Color.argb(65,58,35,22));p.setStrokeWidth(1.3f);
                for(int x=10;x<size;x+=28)canvas.drawLine(x,0,x,size,p);
            }
            return bitmap;
        }

        private void createShadowTarget() {
            int[] tex=new int[1],fbo=new int[1];
            GLES30.glGenTextures(1,tex,0);shadowTexture=tex[0];
            GLES30.glBindTexture(GLES30.GL_TEXTURE_2D,shadowTexture);
            GLES30.glTexImage2D(GLES30.GL_TEXTURE_2D,0,GLES30.GL_DEPTH_COMPONENT24,
                    SHADOW_SIZE,SHADOW_SIZE,0,GLES30.GL_DEPTH_COMPONENT,GLES30.GL_UNSIGNED_INT,null);
            GLES30.glTexParameteri(GLES30.GL_TEXTURE_2D,GLES30.GL_TEXTURE_MIN_FILTER,GLES30.GL_NEAREST);
            GLES30.glTexParameteri(GLES30.GL_TEXTURE_2D,GLES30.GL_TEXTURE_MAG_FILTER,GLES30.GL_NEAREST);
            GLES30.glTexParameteri(GLES30.GL_TEXTURE_2D,GLES30.GL_TEXTURE_WRAP_S,GLES30.GL_CLAMP_TO_EDGE);
            GLES30.glTexParameteri(GLES30.GL_TEXTURE_2D,GLES30.GL_TEXTURE_WRAP_T,GLES30.GL_CLAMP_TO_EDGE);
            GLES30.glTexParameteri(GLES30.GL_TEXTURE_2D,GLES30.GL_TEXTURE_COMPARE_MODE,GLES30.GL_NONE);
            GLES30.glGenFramebuffers(1,fbo,0);shadowFramebuffer=fbo[0];
            GLES30.glBindFramebuffer(GLES30.GL_FRAMEBUFFER,shadowFramebuffer);
            GLES30.glFramebufferTexture2D(GLES30.GL_FRAMEBUFFER,GLES30.GL_DEPTH_ATTACHMENT,
                    GLES30.GL_TEXTURE_2D,shadowTexture,0);
            int[] none={GLES30.GL_NONE};
            GLES30.glDrawBuffers(1,none,0);
            GLES30.glReadBuffer(GLES30.GL_NONE);
            int status=GLES30.glCheckFramebufferStatus(GLES30.GL_FRAMEBUFFER);
            shadowAvailable = status == GLES30.GL_FRAMEBUFFER_COMPLETE;
            if(!shadowAvailable) Log.e(TAG,"Shadow framebuffer incomplete: 0x"+Integer.toHexString(status)+"; continuing without shadows");
            GLES30.glBindFramebuffer(GLES30.GL_FRAMEBUFFER,0);
        }

        private static int createProgram(String vertex,String fragment) {
            int vs=compileShader(GLES30.GL_VERTEX_SHADER,vertex);
            int fs=compileShader(GLES30.GL_FRAGMENT_SHADER,fragment);
            int program=GLES30.glCreateProgram();
            GLES30.glAttachShader(program,vs);GLES30.glAttachShader(program,fs);
            GLES30.glBindAttribLocation(program,0,"aPosition");
            GLES30.glBindAttribLocation(program,1,"aNormal");
            GLES30.glBindAttribLocation(program,2,"aUv");
            GLES30.glLinkProgram(program);
            int[] status=new int[1];GLES30.glGetProgramiv(program,GLES30.GL_LINK_STATUS,status,0);
            if(status[0]==0)throw new RuntimeException("GL program link failed: "+GLES30.glGetProgramInfoLog(program));
            GLES30.glDeleteShader(vs);GLES30.glDeleteShader(fs);
            return program;
        }

        private static int compileShader(int type,String source) {
            int shader=GLES30.glCreateShader(type);
            GLES30.glShaderSource(shader,source);GLES30.glCompileShader(shader);
            int[] status=new int[1];GLES30.glGetShaderiv(shader,GLES30.GL_COMPILE_STATUS,status,0);
            if(status[0]==0)throw new RuntimeException("GL shader compile failed: "+GLES30.glGetShaderInfoLog(shader));
            return shader;
        }

        private static float smoothstep(float a,float b,float x) {
            float t=Math.max(0f,Math.min(1f,(x-a)/(b-a)));
            return t*t*(3f-2f*t);
        }
        private static float unit(int n) {
            int v=n;v=(v^(v>>>16))*0x7feb352d;v=(v^(v>>>15))*0x846ca68b;v^=v>>>16;
            return (v&0x00ffffff)/16777215f;
        }
        private static int hash(int x,int z) {
            int n=x*374761393+z*668265263;n=(n^(n>>>13))*1274126177;return n^(n>>>16);
        }
        private static int clamp(int n){return Math.max(0,Math.min(255,n));}
        private static float channel(int c,int shift){return ((c>>shift)&255)/255f;}
        private static P point(float x,float y,float z){return new P(x,y,z);}
        private static final float[] IDENTITY={1,0,0,0, 0,1,0,0, 0,0,1,0, 0,0,0,1};

        private static final class P {
            final float x,y,z;P(float x,float y,float z){this.x=x;this.y=y;this.z=z;}
        }
        private static final class Builder {
            final ArrayList<Float> vertices=new ArrayList<>();final ArrayList<Integer> indices=new ArrayList<>();
            void vertex(P p,float[] n,float u,float v) {
                vertices.add(p.x);vertices.add(p.y);vertices.add(p.z);
                vertices.add(n[0]);vertices.add(n[1]);vertices.add(n[2]);
                vertices.add(u);vertices.add(v);
                // Sequential indices let all surface types share one compact builder.
                indices.add(indices.size());
            }
        }
        private static final class Mesh {
            final int material,vertexBuffer,indexBuffer,indexCount;
            Mesh(int material,int vb,int ib,int count){this.material=material;vertexBuffer=vb;indexBuffer=ib;indexCount=count;}
        }
        private static final class BlenderHouseMesh {
            final int vertexBuffer,indexBuffer,indexCount;
            final float red,green,blue;
            BlenderHouseMesh(int vb,int ib,int count,float r,float g,float b) {
                vertexBuffer=vb;indexBuffer=ib;indexCount=count;red=r;green=g;blue=b;
            }
        }

        private static final String LIT_VERTEX =
            "#version 300 es\n"+
            "precision highp float;\n"+
            "layout(location=0) in vec3 aPosition;\n"+
            "layout(location=1) in vec3 aNormal;\n"+
            "layout(location=2) in vec2 aUv;\n"+
            "uniform mat4 uViewProjection; uniform mat4 uModel; uniform mat4 uLightVP;\n"+
            "out vec3 vWorldPosition; out vec3 vNormal; out vec2 vUv; out vec4 vShadowPosition;\n"+
            "void main(){ vec4 world=uModel*vec4(aPosition,1.0); vWorldPosition=world.xyz;"+
            " vNormal=normalize(mat3(transpose(inverse(uModel)))*aNormal); vUv=aUv;"+
            " vShadowPosition=uLightVP*world; gl_Position=uViewProjection*world; }\n";

        private static final String LIT_FRAGMENT =
            "#version 300 es\n"+
            "precision highp float;\n"+
            "in vec3 vWorldPosition; in vec3 vNormal; in vec2 vUv; in vec4 vShadowPosition;\n"+
            "uniform sampler2D uTexture; uniform sampler2D uShadowMap; uniform vec3 uTint; uniform vec3 uEmissive;\n"+
            "uniform vec3 uSunDirection; uniform vec3 uSunColor; uniform vec3 uAmbient; uniform vec3 uFogColor; uniform vec3 uCameraPosition;\n"+
            "uniform vec3 uLampPosition[8]; uniform vec3 uLampColor[8]; uniform float uLampRadius[8]; uniform int uLampCount;\n"+
            "uniform vec3 uFlashPosition; uniform vec3 uFlashDirection; uniform int uFlashEnabled;\n"+
            "uniform float uShadowTexel; uniform float uDaylight; uniform float uNight; uniform int uShadowEnabled;\n"+
            "out vec4 fragColor;\n"+
            "float shadowFactor(vec3 N,vec3 L){ vec3 p=vShadowPosition.xyz/vShadowPosition.w; p=p*0.5+0.5;"+
            " if(p.z>1.0||p.x<0.0||p.x>1.0||p.y<0.0||p.y>1.0)return 1.0;"+
            " float bias=max(0.00055*(1.0-dot(N,L)),0.00018); float vis=0.0;"+
            " for(int x=-1;x<=1;x++)for(int y=-1;y<=1;y++){float d=texture(uShadowMap,p.xy+vec2(float(x),float(y))*uShadowTexel).r; vis+=(p.z-bias<=d)?1.0:0.0;} return vis/9.0; }\n"+
            "void main(){ vec3 N=normalize(vNormal); vec3 albedo=texture(uTexture,vUv).rgb*uTint;"+
            " vec3 L=normalize(uSunDirection); float ndl=max(dot(N,L),0.0); float sh=uShadowEnabled==1?shadowFactor(N,L):1.0;"+
            " vec3 lighting=uAmbient+uSunColor*ndl*sh*(0.10+0.90*uDaylight);"+
            " for(int i=0;i<8;i++){if(i>=uLampCount)break; vec3 delta=uLampPosition[i]-vWorldPosition; float dist=length(delta);"+
            " if(dist<uLampRadius[i]){vec3 lp=delta/max(dist,0.001); float atten=1.0-dist/uLampRadius[i]; atten=atten*atten/(1.0+0.18*dist);"+
            " float diffuse=max(dot(N,lp),0.0); lighting+=uLampColor[i]*diffuse*atten*(0.55+1.4*uNight);} }"+
            " if(uFlashEnabled==1){vec3 delta=vWorldPosition-uFlashPosition;float dist=length(delta);vec3 dir=normalize(delta);"+
            " float cone=smoothstep(0.78,0.93,dot(dir,normalize(uFlashDirection)));float atten=max(0.0,1.0-dist/10.0);"+
            " float diffuse=max(dot(N,normalize(-delta)),0.0); lighting+=vec3(1.0,0.78,0.49)*cone*atten*atten*diffuse*2.8;}"+
            " vec3 color=albedo*lighting+uEmissive*(0.25+uNight*1.6);"+
            " float distanceToCamera=length(uCameraPosition-vWorldPosition); float fog=1.0-exp(-distanceToCamera*0.010);"+
            " color=mix(color,uFogColor,clamp(fog,0.0,0.48));"+
            " color=color/(color+vec3(1.0)); color=pow(color,vec3(1.0/2.2)); fragColor=vec4(color,1.0); }\n";

        private static final String SHADOW_VERTEX =
            "#version 300 es\nprecision highp float;\nlayout(location=0) in vec3 aPosition;\n"+
            "uniform mat4 uLightVP; uniform mat4 uModel;\nvoid main(){gl_Position=uLightVP*uModel*vec4(aPosition,1.0);}\n";
        private static final String SHADOW_FRAGMENT =
            "#version 300 es\nprecision highp float;\nvoid main(){}\n";
    }
}