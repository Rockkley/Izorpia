package com.codex.isogrind;

import android.app.Activity;
import android.content.Context;
import android.graphics.Bitmap;
import android.graphics.BitmapFactory;
import android.graphics.Canvas;
import android.graphics.Color;
import android.graphics.ComposeShader;
import android.graphics.LinearGradient;
import android.graphics.LightingColorFilter;
import android.graphics.Matrix;
import android.graphics.Paint;
import android.graphics.Path;
import android.graphics.PorterDuff;
import android.graphics.PorterDuffXfermode;
import android.graphics.RadialGradient;
import android.graphics.Rect;
import android.graphics.RectF;
import android.graphics.Shader;
import android.graphics.Typeface;
import android.os.Bundle;
import android.util.SparseIntArray;
import android.util.Log;
import android.view.MotionEvent;
import android.view.View;
import android.view.WindowManager;
import android.widget.FrameLayout;

import java.io.IOException;
import java.io.InputStream;
import java.util.ArrayList;
import java.util.Collections;
import java.util.Comparator;

public class MainActivity extends Activity {
    private RpgView game;
    private IsometricGLSurfaceView world;

    @Override public void onCreate(Bundle state) {
        super.onCreate(state);
        getWindow().addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON);
        hideSystemUi();
        game = new RpgView(this);
        world = new IsometricGLSurfaceView(this);
        game.attachWorld(world);
        FrameLayout root = new FrameLayout(this);
        root.setClipChildren(true);
        root.addView(world, new FrameLayout.LayoutParams(
                FrameLayout.LayoutParams.MATCH_PARENT, FrameLayout.LayoutParams.MATCH_PARENT));
        root.addView(game, new FrameLayout.LayoutParams(
                FrameLayout.LayoutParams.MATCH_PARENT, FrameLayout.LayoutParams.MATCH_PARENT));
        setContentView(root);
    }

    @Override protected void onResume() {
        super.onResume();
        if (world != null) world.onResume();
    }

    @Override protected void onPause() {
        if (world != null) world.onPause();
        super.onPause();
    }

    private void hideSystemUi() {
        getWindow().getDecorView().setSystemUiVisibility(
                View.SYSTEM_UI_FLAG_IMMERSIVE_STICKY |
                View.SYSTEM_UI_FLAG_LAYOUT_STABLE |
                View.SYSTEM_UI_FLAG_LAYOUT_HIDE_NAVIGATION |
                View.SYSTEM_UI_FLAG_LAYOUT_FULLSCREEN |
                View.SYSTEM_UI_FLAG_HIDE_NAVIGATION |
                View.SYSTEM_UI_FLAG_FULLSCREEN);
    }

    @Override public void onWindowFocusChanged(boolean hasFocus) {
        super.onWindowFocusChanged(hasFocus);
        if (hasFocus) hideSystemUi();
    }

    private static final class RpgView extends View {
        private static final int TURN_LEFT = 1;
        private static final int TURN_RIGHT = 2;
        private static final int WALK = 3;
        private static final int RUN = 4;
        private static final int BACK = 5;
        private static final int TURN_AROUND = 6;
        private static final int FLASHLIGHT = 7;
        // A compact village arranged around a broad north-south lane and a central east-west street.
        private static final Building[] BUILDINGS = {
                new Building(-10.0f, -8.0f, 4.85f, 4.25f, 0.02f, 1.62f, 0),
                new Building(-4.2f, -8.0f, 3.65f, 4.05f, -0.06f, 1.22f, 1),
                new Building(4.2f, -8.0f, 4.55f, 4.15f, 0.15f, 1.43f, 2),
                new Building(10.0f, -8.0f, 3.85f, 5.05f, -0.03f, 1.76f, 3),
                new Building(-10.0f, 8.0f, 4.25f, 5.10f, -0.16f, 1.48f, 2),
                new Building(-4.2f, 8.0f, 4.75f, 3.80f, 0.04f, 1.30f, 3),
                new Building(4.2f, 8.0f, 3.75f, 4.65f, -0.20f, 1.58f, 0),
                new Building(10.0f, 8.0f, 4.90f, 4.10f, 0.08f, 1.38f, 1),
                new Building(-15.0f, 0.0f, 4.95f, 4.35f, 0.24f, 1.56f, 3),
                new Building(15.0f, 0.0f, 3.95f, 5.15f, -0.18f, 1.66f, 2),
                new Building(-10.0f, -16.0f, 3.55f, 4.50f, -0.08f, 1.24f, 1),
                new Building(10.0f, 16.0f, 4.65f, 3.75f, 0.19f, 1.50f, 0)
        };
        private static final int SIDE_TURN_LAST_FRAME = 2;
        private static final int DARK = Color.rgb(24, 40, 34);
        private static final int CREAM = Color.rgb(244, 238, 215);
        private static final int MINT = Color.rgb(159, 229, 151);
        private static final int[][] STYLE_WALL_COLORS = {
                { Color.rgb(181, 155, 118), Color.rgb(148, 120, 91), Color.rgb(112, 91, 72), Color.rgb(158, 135, 105) },
                { Color.rgb(187, 164, 130), Color.rgb(151, 128, 102), Color.rgb(121, 98, 77), Color.rgb(168, 143, 112) },
                { Color.rgb(162, 151, 123), Color.rgb(126, 118, 98), Color.rgb(99, 93, 78), Color.rgb(146, 132, 108) },
                { Color.rgb(193, 177, 151), Color.rgb(159, 142, 118), Color.rgb(122, 111, 93), Color.rgb(173, 155, 129) }
        };
        private static final int[] ROOF_FRONT_COLORS = {
                Color.rgb(104, 55, 42), Color.rgb(76, 88, 91),
                Color.rgb(126, 67, 44), Color.rgb(79, 76, 67)
        };
        private static final int[] ROOF_BACK_COLORS = {
                Color.rgb(139, 70, 49), Color.rgb(104, 119, 121),
                Color.rgb(157, 84, 54), Color.rgb(106, 101, 88)
        };
        private static final int[] ROOF_GABLE_COLORS = {
                Color.rgb(119, 77, 54), Color.rgb(105, 112, 105),
                Color.rgb(137, 84, 57), Color.rgb(109, 105, 91)
        };
        private static final Lamp[] STREET_LAMPS = {
                new Lamp(-2.8f, 0.0f, 2.55f), new Lamp(2.8f, 0.0f, 2.55f),
                new Lamp(0.0f, -3.0f, 2.55f), new Lamp(0.0f, 3.0f, 2.55f),
                new Lamp(-6.1f, -13.0f, 2.45f), new Lamp(6.1f, -13.0f, 2.45f),
                new Lamp(-6.1f, 13.0f, 2.45f), new Lamp(6.1f, 13.0f, 2.45f)
        };
        private static final String[] SHORT_DIRECTIONS = {"СЗ", "С", "СВ", "В", "ЮВ", "Ю", "ЮЗ", "З"};
        private static final Comparator<Entity> DEPTH_ORDER = new Comparator<Entity>() {
            @Override public int compare(Entity a, Entity b) {
                return Float.compare(a.depth, b.depth);
            }
        };

        private final Paint paint = new Paint(Paint.ANTI_ALIAS_FLAG);
        private final Paint text = new Paint(Paint.ANTI_ALIAS_FLAG | Paint.SUBPIXEL_TEXT_FLAG);
        private final Paint spritePaint = new Paint();
        private final Paint lightPaint = new Paint(Paint.ANTI_ALIAS_FLAG);
        private final Paint shadowPaint = new Paint(Paint.ANTI_ALIAS_FLAG);
        private final Paint lightPoolPaint = new Paint(Paint.ANTI_ALIAS_FLAG);
        private final Typeface uiRegular = Typeface.create("sans-serif", Typeface.NORMAL);
        private final Typeface uiBold = Typeface.create("sans-serif", Typeface.BOLD);
        private final Shader lightPoolShader = new RadialGradient(0f, 0f, 1f,
                new int[] { Color.argb(112, 255, 190, 118), Color.argb(66, 255, 173, 102),
                        Color.argb(20, 255, 160, 92), Color.TRANSPARENT },
                new float[] { 0f, 0.32f, 0.68f, 1f }, Shader.TileMode.CLAMP);
        private final PorterDuffXfermode screenBlend = new PorterDuffXfermode(PorterDuff.Mode.SCREEN);
        private final Shader softShadowShader = new RadialGradient(0f, 0f, 1f,
                new int[] { Color.argb(72, 17, 25, 18), Color.argb(34, 17, 25, 18), Color.TRANSPARENT },
                new float[] { 0f, 0.55f, 1f }, Shader.TileMode.CLAMP);
        private final Path shape = new Path();
        private final Path lightCone = new Path();
        private final Rect spriteSource = new Rect();
        private final RectF rounded = new RectF();
        private final SparseIntArray pointers = new SparseIntArray();
        private final ArrayList<Entity> entities = new ArrayList<>();
        private final ArrayList<Entity> entityPool = new ArrayList<>();
        private final SparseIntArray worldObjectCache = new SparseIntArray();
        private final float[] shadowPointX = new float[8];
        private final float[] shadowPointY = new float[8];
        private final float[] shadowHullX = new float[16];
        private final float[] shadowHullY = new float[16];
        private final float[] shadowGradientValues = new float[9];
        private final Matrix shadowGradientMatrix = new Matrix();
        private final Matrix wallTextureMatrix = new Matrix();
        private final float[] wallTextureMatrixValues = new float[9];
        private final Matrix groundLightMatrix = new Matrix();
        private final float[] groundLightMatrixValues = new float[9];
        private final Bitmap[][] wallTextureCache = new Bitmap[4][4];
        private final Bitmap[] treeSpriteCache = new Bitmap[8];
        private final Paint[] wallShadePaints = new Paint[7];
        private final Paint treeBitmapPaint = new Paint(Paint.FILTER_BITMAP_FLAG | Paint.DITHER_FLAG);
        private final Shader shadowGradientShader = new LinearGradient(0f, 0f, 0f, 1f,
                new int[] { Color.argb(62, 12, 17, 12), Color.argb(46, 12, 17, 12),
                        Color.argb(22, 12, 17, 12), Color.TRANSPARENT },
                new float[] { 0f, 0.28f, 0.68f, 1f }, Shader.TileMode.CLAMP);
        private final float[] roofPointX = new float[4];
        private final float[] roofPointY = new float[4];
        private int entityPoolCursor;
        private int visibleTileCount, visibleEntityCount;
        private long profileWindowStart;
        private int profileFrames;
        private long profileUpdateNanos, profileWorldNanos, profileLightingNanos, profileUiNanos;
        private int cachedClockMinute = -1;
        private String cachedClockText = "08:00";
        private float daylightFactor = 1f, nightFactor;
        private final float density;
        private IsometricGLSurfaceView glWorld;

        void attachWorld(IsometricGLSurfaceView renderer) {
            glWorld = renderer;
        }

        private Bitmap spriteSheet, backWalkSheet, frontWalkSheet, runAwaySheet, runTowardSheet;
        private Bitmap turnSheet, walkTurnSheet, runTurnSheet, walkTurnFrontSheet, runTurnFrontSheet;
        private Bitmap turnToFrontWalkSheet, turnToFrontRunSheet, turnToBackWalkSheet, turnToBackRunSheet;
        private SpriteFrame[] directionFrames, backWalkFrames, frontWalkFrames, runAwayFrames, runTowardFrames;
        private SpriteFrame[] turnFrames, walkTurnFrames, runTurnFrames, walkTurnFrontFrames, runTurnFrontFrames;
        private SpriteFrame[] turnToFrontWalkFrames, turnToFrontRunFrames, turnToBackWalkFrames, turnToBackRunFrames;
        private float directionRefHeight, backWalkRefHeight, frontWalkRefHeight, runAwayRefHeight, runTowardRefHeight;
        private float turnRefHeight, walkTurnRefHeight, runTurnRefHeight, walkTurnFrontRefHeight, runTurnFrontRefHeight;
        private float turnToFrontWalkRefHeight, turnToFrontRunRefHeight, turnToBackWalkRefHeight, turnToBackRunRefHeight;
        private float w, h, tileW, tileH, centerX, centerY, playerScreenX, playerScreenY;
        private float px, pz, cameraWorldX, cameraWorldZ, cameraIdleTime;
        private float cameraAnchorOffsetX, cameraAnchorVelocityX;
        private float cameraAnchorOffsetY, cameraAnchorVelocity;
        private float cameraSwayPhase, cameraSwayX, cameraSwayY;
        private boolean cameraWorldInitialized, cameraWasMoving;
        private float cameraStep, cameraFrom, cameraTarget, cameraAnim = 1f, cameraAnimDuration = 0.30f;
        private float cameraAnimDelayRemaining;
        private float headingStep, headingFromStep, headingTargetStep, headingAnim = 1f, headingAnimDuration = 0.30f;
        private float cameraCos = 1f, cameraSin;
        private float projXX, projXZ, projYX, projYZ;
        private float animationFrameAccumulator, speed, messageTime;
        private float gameTimeHours = 8f;
        private float sunScreenDx = -0.35f, sunScreenDy = 0.55f;
        private boolean isNight;
        private float flashlightAimStep, flashlightSwayPhase, flashlightScreenDx, flashlightScreenDy;
        private float flashlightHandX, flashlightHandY;
        private float lightShaderWidth = -1f, lightShaderLength = -1f;
        private Shader lightGlowShader, handGlowShader;
        private int animationFrame;
        private boolean wasMoving, lastAnimationRun, lastAnimationFront, hasFlashlightHandPoint;
        private long lastFrame;
        private int heading;
        private String message = "Удерживай ШАГ или БЕГ для движения";
        private boolean walkHeld, runHeld, cameraFront, flashlightOn;
        private boolean facingBackward, faceTurnActive, sideTurnActive;
        private boolean faceTurnChangesDirection;
        private boolean sideTurnUsesFrontSheet, turnAroundActive, turnAroundUsesRunSheet, turnAroundFrontView;
        private float faceTurnElapsed, faceTurnDuration = 0.48f, faceTurnFromFrame, faceTurnToFrame;
        private float faceTurnFromAimOffset, faceTurnToAimOffset, sideTurnElapsed, sideTurnDuration;
        private float turnAroundElapsed, turnAroundDuration, turnAroundFrame, turnAroundRefHeight;
        private int sideTurnDirection, sideTurnStartFrame, sideTurnMiddleFrame, sideTurnFrame, sideTurnCycles = 1, lastTurnDirection = 1;
        private boolean sideTurnUsesMovementSheet, sideTurnUsesRunSheet;
        private Bitmap turnAroundSheet;
        private SpriteFrame[] turnAroundFrames;
        private static final float[][] STREET_PROP_COLLIDERS = {
                {-7.5f,-2.42f,0.62f}, {7.5f,2.42f,0.62f},
                {-13.0f,-2.42f,0.66f}, {13.0f,2.42f,0.66f},
                {-3.8f,-2.46f,0.30f}, {3.8f,2.46f,0.30f},
                {-18.0f,-2.46f,0.22f}, {18.0f,2.46f,0.22f}
        };

        RpgView(Context context) {
            super(context);
            density = getResources().getDisplayMetrics().density;
            setLayerType(View.LAYER_TYPE_HARDWARE, null);
            for (int i = 0; i < wallShadePaints.length; i++) {
                int multiplier = Math.min(255, Math.round((0.72f + i * 0.09f) * 255f));
                Paint shadePaint = new Paint(Paint.ANTI_ALIAS_FLAG | Paint.FILTER_BITMAP_FLAG);
                shadePaint.setColorFilter(new LightingColorFilter(Color.rgb(multiplier, multiplier, multiplier), 0));
                wallShadePaints[i] = shadePaint;
            }
            for (int style = 0; style < wallTextureCache.length; style++) {
                for (int side = 0; side < wallTextureCache[style].length; side++) {
                    wallTextureCache[style][side] = createWallTexture(style, side);
                }
            }
            for (int i = 0; i < treeSpriteCache.length; i++) {
                treeSpriteCache[i] = createTreeSprite(i);
            }
            paint.setStrokeJoin(Paint.Join.ROUND);
            paint.setStrokeCap(Paint.Cap.ROUND);
            spritePaint.setFilterBitmap(false);
            text.setTypeface(Typeface.create("sans-serif", Typeface.NORMAL));
            spriteSheet = loadSprite(context, "characters/human_iso_walk_8dir.png");
            backWalkSheet = loadSprite(context, "characters/walk_away_24.png");
            frontWalkSheet = loadSprite(context, "characters/walk_toward_24.png");
            runAwaySheet = loadSprite(context, "characters/run_away_24.png");
            runTowardSheet = loadSprite(context, "characters/run_toward_24.png");
            turnSheet = loadSprite(context, "characters/turn_180_12.png");
            walkTurnSheet = loadSprite(context, "characters/turn_walk_12.png");
            runTurnSheet = loadSprite(context, "characters/turn_run_12.png");
            walkTurnFrontSheet = loadSprite(context, "characters/turn_walk_toward_12.png");
            runTurnFrontSheet = loadSprite(context, "characters/turn_run_toward_12.png");
            turnToFrontWalkSheet = loadSprite(context, "characters/turn_back_walk_12.png");
            turnToFrontRunSheet = loadSprite(context, "characters/turn_back_run_12.png");
            turnToBackWalkSheet = loadSprite(context, "characters/turn_forward_walk_12.png");
            turnToBackRunSheet = loadSprite(context, "characters/turn_forward_run_12_alpha.png");
            directionFrames = scanSpriteFrames(spriteSheet, 8, 4);
            backWalkFrames = scanSpriteFrames(backWalkSheet, 6, 4);
            frontWalkFrames = stabilizeSpriteAnchors(frontWalkSheet,
                    scanSpriteFrames(frontWalkSheet, 6, 4), 6);
            runAwayFrames = scanSpriteFrames(runAwaySheet, 6, 4);
            runTowardFrames = stabilizeSpriteAnchors(runTowardSheet,
                    scanSpriteFrames(runTowardSheet, 6, 4), 6);
            turnFrames = scanSpriteFrames(turnSheet, 4, 3);
            walkTurnFrames = scanSpriteFrames(walkTurnSheet, 4, 3);
            runTurnFrames = scanSpriteFrames(runTurnSheet, 4, 3);
            walkTurnFrontFrames = scanSpriteFrames(walkTurnFrontSheet, 4, 3);
            runTurnFrontFrames = scanSpriteFrames(runTurnFrontSheet, 4, 3);
            turnToFrontWalkFrames = scanSpriteFrames(turnToFrontWalkSheet, 4, 3);
            turnToFrontRunFrames = scanSpriteFrames(turnToFrontRunSheet, 4, 3);
            turnToBackWalkFrames = scanSpriteFrames(turnToBackWalkSheet, 4, 3);
            turnToBackRunFrames = scanSpriteFrames(turnToBackRunSheet, 4, 3);
            directionRefHeight = averageFrameHeight(directionFrames);
            backWalkRefHeight = averageFrameHeight(backWalkFrames);
            frontWalkRefHeight = averageFrameHeight(frontWalkFrames);
            runAwayRefHeight = averageFrameHeight(runAwayFrames);
            runTowardRefHeight = averageFrameHeight(runTowardFrames);
            turnRefHeight = averageFrameHeight(turnFrames);
            walkTurnRefHeight = averageFrameHeight(walkTurnFrames);
            runTurnRefHeight = averageFrameHeight(runTurnFrames);
            walkTurnFrontRefHeight = averageFrameHeight(walkTurnFrontFrames);
            runTurnFrontRefHeight = averageFrameHeight(runTurnFrontFrames);
            turnToFrontWalkRefHeight = averageFrameHeight(turnToFrontWalkFrames);
            turnToFrontRunRefHeight = averageFrameHeight(turnToFrontRunFrames);
            turnToBackWalkRefHeight = averageFrameHeight(turnToBackWalkFrames);
            turnToBackRunRefHeight = averageFrameHeight(turnToBackRunFrames);
        }

        private Bitmap loadSprite(Context context, String name) {
            try (InputStream in = context.getAssets().open(name)) {
                return BitmapFactory.decodeStream(in);
            } catch (IOException ignored) {
                return null;
            }
        }
        private SpriteFrame[] scanSpriteFrames(Bitmap bitmap, int columns, int rows) {
            if (bitmap == null) return null;
            int width = bitmap.getWidth(), height = bitmap.getHeight();
            int[] pixels = new int[width * height];
            bitmap.getPixels(pixels, 0, width, 0, 0, width, height);
            SpriteFrame[] frames = new SpriteFrame[columns * rows];

            for (int row = 0; row < rows; row++) {
                int cellTop = Math.round(row * height / (float) rows);
                int cellBottom = Math.round((row + 1) * height / (float) rows);
                for (int column = 0; column < columns; column++) {
                    int cellLeft = Math.round(column * width / (float) columns);
                    int cellRight = Math.round((column + 1) * width / (float) columns);
                    int minX = cellRight, minY = cellBottom, maxX = cellLeft - 1, maxY = cellTop - 1;
                    for (int y = cellTop; y < cellBottom; y++) {
                        int offset = y * width;
                        for (int x = cellLeft; x < cellRight; x++) {
                            if ((pixels[offset + x] >>> 24) <= 24) continue;
                            if (x < minX) minX = x;
                            if (x > maxX) maxX = x;
                            if (y < minY) minY = y;
                            if (y > maxY) maxY = y;
                        }
                    }
                    if (maxX < minX || maxY < minY) {
                        frames[row * columns + column] = new SpriteFrame(cellLeft, cellTop, cellRight, cellBottom,
                                (cellLeft + cellRight) * 0.5f,
                                (cellLeft + cellRight) * 0.5f, (cellTop + cellBottom) * 0.5f,
                                (cellLeft + cellRight) * 0.5f, (cellTop + cellBottom) * 0.5f);
                        continue;
                    }

                    int torsoTop = minY + Math.round((maxY - minY) * 0.22f);
                    int torsoBottom = minY + Math.round((maxY - minY) * 0.60f);
                    int coreLeft = maxX, coreRight = minX;
                    for (int y = torsoTop; y <= torsoBottom; y++) {
                        int offset = y * width;
                        for (int x = minX; x <= maxX; x++) {
                            if ((pixels[offset + x] >>> 24) <= 24) continue;
                            if (x < coreLeft) coreLeft = x;
                            if (x > coreRight) coreRight = x;
                        }
                    }
                    float anchor = coreRight >= coreLeft ? (coreLeft + coreRight + 1) * 0.5f : (minX + maxX + 1) * 0.5f;
                    float[] hands = findHandPoints(pixels, width, minX, maxX, minY, maxY, anchor);
                    frames[row * columns + column] = new SpriteFrame(minX, minY, maxX + 1, maxY + 1, anchor,
                            hands[0], hands[1], hands[2], hands[3]);
                }
            }
            return frames;
        }

        private float[] findHandPoints(int[] pixels, int width, int minX, int maxX, int minY, int maxY,
                                       float fallbackX) {
            int height = Math.max(1, maxY - minY + 1);
            int sampleTop = minY + Math.round(height * 0.40f);
            int sampleBottom = minY + Math.round(height * 0.80f);
            int first = -1, last = -1;
            for (int y = sampleTop; y <= sampleBottom; y++) {
                int offset = y * width;
                for (int x = minX; x <= maxX; x++) {
                    int color = pixels[offset + x];
                    if ((color >>> 24) <= 24) continue;
                    int red = (color >>> 16) & 255;
                    int green = (color >>> 8) & 255;
                    int blue = color & 255;
                    if (red < 118 || green < 68 || blue < 34 || red - green < 15 || green - blue < 7) continue;
                    int index = x - minX;
                    if (first < 0 || index < first) first = index;
                    if (index > last) last = index;
                }
            }
            if (first < 0) {
                float fallbackY = minY + height * 0.58f;
                return new float[] { fallbackX, fallbackY, fallbackX, fallbackY };
            }

            int leftLimit = Math.min(last, first + 10);
            int rightLimit = Math.max(first, last - 10);
            float leftX = 0f, leftY = 0f, rightX = 0f, rightY = 0f;
            int leftCount = 0, rightCount = 0;
            for (int i = first; i <= leftLimit; i++) {
                for (int y = sampleTop; y <= sampleBottom; y++) {
                    int color = pixels[y * width + minX + i];
                    int red = (color >>> 16) & 255, green = (color >>> 8) & 255, blue = color & 255;
                    if ((color >>> 24) <= 24 || red < 118 || green < 68 || blue < 34 ||
                            red - green < 15 || green - blue < 7) continue;
                    leftX += minX + i;
                    leftY += y;
                    leftCount++;
                }
            }
            for (int i = rightLimit; i <= last; i++) {
                for (int y = sampleTop; y <= sampleBottom; y++) {
                    int color = pixels[y * width + minX + i];
                    int red = (color >>> 16) & 255, green = (color >>> 8) & 255, blue = color & 255;
                    if ((color >>> 24) <= 24 || red < 118 || green < 68 || blue < 34 ||
                            red - green < 15 || green - blue < 7) continue;
                    rightX += minX + i;
                    rightY += y;
                    rightCount++;
                }
            }
            float fallbackY = minY + height * 0.58f;
            return new float[] {
                    leftCount == 0 ? fallbackX : leftX / leftCount,
                    leftCount == 0 ? fallbackY : leftY / leftCount,
                    rightCount == 0 ? fallbackX : rightX / rightCount,
                    rightCount == 0 ? fallbackY : rightY / rightCount
            };
        }

        /**
         * Use one shared horizontal torso anchor for a whole front-facing animation.
         * Per-frame silhouette bounds include swinging arms and can otherwise move the
         * detected anchor a few pixels left/right, making the character visibly jitter.
         */
        private SpriteFrame[] stabilizeSpriteAnchors(Bitmap sheet, SpriteFrame[] frames, int columns) {
            if (sheet == null || frames == null || frames.length == 0 || columns <= 0) return frames;
            float anchorOffset = 0f;
            int count = 0;
            int width = sheet.getWidth();
            for (int i = 0; i < frames.length; i++) {
                SpriteFrame frame = frames[i];
                if (frame == null) continue;
                int cellLeft = Math.round((i % columns) * width / (float) columns);
                anchorOffset += frame.anchorX - cellLeft;
                count++;
            }
            if (count == 0) return frames;
            anchorOffset /= count;

            SpriteFrame[] stable = new SpriteFrame[frames.length];
            for (int i = 0; i < frames.length; i++) {
                SpriteFrame frame = frames[i];
                if (frame == null) continue;
                int cellLeft = Math.round((i % columns) * width / (float) columns);
                stable[i] = new SpriteFrame(frame.left, frame.top, frame.right, frame.bottom,
                        cellLeft + anchorOffset, frame.leftHandX, frame.leftHandY,
                        frame.rightHandX, frame.rightHandY);
            }
            return stable;
        }

        private float averageFrameHeight(SpriteFrame[] frames) {
            if (frames == null || frames.length == 0) return 1f;
            float total = 0f;
            int count = 0;
            for (SpriteFrame frame : frames) {
                if (frame == null) continue;
                total += frame.bottom - frame.top;
                count++;
            }
            return count == 0 ? 1f : total / count;
        }
        @Override protected void onDraw(Canvas canvas) {
            super.onDraw(canvas);
            long now = System.nanoTime();
            float dt = lastFrame == 0 ? 0.016f : Math.min(0.05f, (now - lastFrame) / 1_000_000_000f);
            lastFrame = now;
            w = getWidth();
            h = getHeight();
            tileW = 68f * density;
            tileH = tileW * 0.52f;
            centerX = w * 0.5f;
            centerY = h * 0.5f;

            long phaseStart = System.nanoTime();
            update(dt);
            long updateEnd = System.nanoTime();

            float angle = -cameraStep * ((float) Math.PI / 4f);
            cameraCos = (float) Math.cos(angle);
            cameraSin = (float) Math.sin(angle);
            projXX = (cameraCos - cameraSin) * tileW * 0.5f;
            projXZ = (-cameraSin - cameraCos) * tileW * 0.5f;
            projYX = (cameraCos + cameraSin) * tileH * 0.5f;
            projYZ = (cameraCos - cameraSin) * tileH * 0.5f;

            playerScreenX = projectX(px, pz);
            playerScreenY = projectY(px, pz);
            if (glWorld != null && !glWorld.hasFailed()) {
                boolean moving = (walkHeld || runHeld) && !(faceTurnActive && faceTurnChangesDirection);
                glWorld.setGameState(px, pz, cameraWorldX, cameraWorldZ, cameraStep,
                        headingStep + (facingBackward ? 4f : 0f), flashlightAimStep,
                        gameTimeHours, flashlightOn, moving, runHeld, animationFrame);
            } else {
                // Keep a safe Canvas fallback if the GL surface cannot be attached.
                drawWorld(canvas);
                drawDayNightLighting(canvas);
            }
            long worldEnd = System.nanoTime();
            long lightingEnd = worldEnd;
            drawHud(canvas);
            drawControls(canvas);
            long uiEnd = System.nanoTime();
            recordFrameProfile(now, updateEnd - phaseStart, worldEnd - updateEnd,
                    lightingEnd - worldEnd, uiEnd - lightingEnd);
            // Android schedules this on the next display vsync. The old 24 ms
            // post-draw delay was reducing the frame rate even when rendering was fast.
            postInvalidateOnAnimation();
        }

        private float smoothStep(float edge0, float edge1, float value) {
            float t = Math.max(0f, Math.min(1f, (value - edge0) / (edge1 - edge0)));
            return t * t * (3f - 2f * t);
        }

        private void recordFrameProfile(long frameTime, long updateNs, long worldNs,
                                        long lightingNs, long uiNs) {
            if (profileWindowStart == 0L) profileWindowStart = frameTime;
            profileFrames++;
            profileUpdateNanos += updateNs;
            profileWorldNanos += worldNs;
            profileLightingNanos += lightingNs;
            profileUiNanos += uiNs;
            long elapsed = frameTime - profileWindowStart;
            if (elapsed >= 2_000_000_000L) {
                double scale = 1_000_000.0 / Math.max(1, profileFrames);
                double fps = profileFrames * 1_000_000_000.0 / Math.max(1L, elapsed);
                double cpuMs = (profileUpdateNanos + profileWorldNanos +
                        profileLightingNanos + profileUiNanos) * scale;
                Log.i("IzorpiaPerf", "fps=" + Math.round(fps) +
                        " cpuMs=" + String.format(java.util.Locale.ROOT, "%.2f", cpuMs) +
                        " update=" + String.format(java.util.Locale.ROOT, "%.2f", profileUpdateNanos * scale) +
                        " world=" + String.format(java.util.Locale.ROOT, "%.2f", profileWorldNanos * scale) +
                        " light=" + String.format(java.util.Locale.ROOT, "%.2f", profileLightingNanos * scale) +
                        " ui=" + String.format(java.util.Locale.ROOT, "%.2f", profileUiNanos * scale) +
                        " tiles=" + visibleTileCount + " entities=" + visibleEntityCount);
                profileWindowStart = frameTime;
                profileFrames = 0;
                profileUpdateNanos = profileWorldNanos = profileLightingNanos = profileUiNanos = 0L;
            }
        }

        private void update(float dt) {
            if (cameraAnimDelayRemaining > 0f) {
                cameraAnimDelayRemaining = Math.max(0f, cameraAnimDelayRemaining - dt);
            } else if (cameraAnim < 1f) {
                cameraAnim = Math.min(1f, cameraAnim + dt / cameraAnimDuration);
                float t = cameraAnim * cameraAnim * (3f - 2f * cameraAnim);
                cameraStep = cameraFrom + (cameraTarget - cameraFrom) * t;
                if (cameraAnim >= 1f) cameraStep = cameraTarget;
            }
            if (headingAnim < 1f) {
                headingAnim = Math.min(1f, headingAnim + dt / headingAnimDuration);
                float t = headingAnim * headingAnim * (3f - 2f * headingAnim);
                headingStep = headingFromStep + (headingTargetStep - headingFromStep) * t;
                if (headingAnim >= 1f) headingStep = headingTargetStep;
            }

            if (faceTurnActive) {
                faceTurnElapsed = Math.min(faceTurnDuration, faceTurnElapsed + dt);
                if (faceTurnElapsed >= faceTurnDuration) {
                    faceTurnActive = false;
                    faceTurnChangesDirection = false;
                }
            }
            if (turnAroundActive) {
                turnAroundElapsed = Math.min(turnAroundDuration, turnAroundElapsed + dt);
                float progress = Math.min(1f, turnAroundElapsed / turnAroundDuration);
                turnAroundFrame = progress * (turnAroundFrames.length - 1);
                if (turnAroundElapsed >= turnAroundDuration) turnAroundActive = false;
            }
            if (sideTurnActive) {
                sideTurnElapsed = Math.min(sideTurnDuration, sideTurnElapsed + dt);
                if (sideTurnUsesMovementSheet) {
                    float progress = Math.min(1f, sideTurnElapsed / sideTurnDuration);
                    sideTurnFrame = Math.round(progress * SIDE_TURN_LAST_FRAME);
                }
                if (sideTurnElapsed >= sideTurnDuration) {
                    sideTurnActive = false;
                    sideTurnUsesMovementSheet = false;
                }
            }

            if (!cameraWorldInitialized) {
                cameraWorldX = px;
                cameraWorldZ = pz;
                cameraWorldInitialized = true;
            }
            boolean movementRequested = walkHeld || runHeld;
            boolean moving = movementRequested && !(faceTurnActive && faceTurnChangesDirection);
            float previousX = px, previousZ = pz;
            speed = moving ? (runHeld ? 4.25f : 2.05f) : 0f;
            boolean visibleFront = cameraFront;
            if (moving) {
                if (!wasMoving || lastAnimationRun != runHeld || lastAnimationFront != visibleFront) {
                    animationFrame = 0;
                    animationFrameAccumulator = 0f;
                }
                float facingStep = headingStep + (facingBackward ? 4f : 0f);
                float angle = (facingStep - 1f) * ((float) Math.PI / 4f);
                float nextX = px + (float) Math.sin(angle) * speed * dt;
                float nextZ = pz - (float) Math.cos(angle) * speed * dt;
                moveWithCollision(nextX - px, nextZ - pz);
                animationFrameAccumulator += dt * (runHeld ? 30f : 24f);
                int framesToAdvance = (int) animationFrameAccumulator;
                if (framesToAdvance > 0) {
                    animationFrameAccumulator -= framesToAdvance;
                    animationFrame = (animationFrame + framesToAdvance) % 24;
                }
            } else {
                animationFrame = 0;
                animationFrameAccumulator = 0f;
            }
            boolean actuallyMoved = Math.abs(px - previousX) + Math.abs(pz - previousZ) > 0.00001f;
            float movementVelocityX = dt > 0f ? (px - previousX) / dt : 0f;
            float movementVelocityZ = dt > 0f ? (pz - previousZ) / dt : 0f;
            updateCameraFollow(dt, actuallyMoved, runHeld, movementVelocityX, movementVelocityZ);
            wasMoving = moving;
            if (moving) {
                lastAnimationRun = runHeld;
                lastAnimationFront = visibleFront;
            }
            flashlightSwayPhase += dt * (moving ? (runHeld ? 10f : 6f) : 0f);
            // A restrained screen-space camera sway adds weight without making the
            // isometric scene drift away from the character or the touch controls.
            cameraSwayPhase += dt * (moving ? (runHeld ? 7.2f : 5.0f) : 0.72f);
            float swayUnit = tileW > 0f ? tileW : 56f * density;
            // Keep the horizontal camera axis locked to the player; lateral sway looks
            // like sprite animation jitter, especially while using the front-facing sheet.
            cameraSwayX = 0f;
            cameraSwayY = (float) Math.sin(cameraSwayPhase * 2f + 0.55f) * swayUnit *
                    (moving ? 0.004f : 0.0015f);
            float aimOffset = facingBackward ? 4f : 0f;
            if (faceTurnActive && faceTurnChangesDirection) {
                float progress = Math.min(1f, faceTurnElapsed / faceTurnDuration);
                progress = progress * progress * (3f - 2f * progress);
                aimOffset = faceTurnFromAimOffset +
                        (faceTurnToAimOffset - faceTurnFromAimOffset) * progress;
            }
            flashlightAimStep = headingStep + aimOffset;
            // One complete in-game day lasts exactly three real minutes.
            gameTimeHours = (gameTimeHours + dt / 7.5f) % 24f;
            float sunAngle = (gameTimeHours - 6f) * ((float)Math.PI / 12f);
            float sunElevation = (float) Math.sin(sunAngle);
            // Solar elevation follows the day arc; these values track the horizontal
            // east-to-west direction in world space for coherent ground shadows.
            float sunAzimuth = (gameTimeHours - 12f) * ((float) Math.PI / 12f);
            sunScreenDx = (float) Math.cos(sunAzimuth);
            sunScreenDy = (float) Math.sin(sunAzimuth);
            // Spread sunrise and sunset over roughly two in-game hours instead
            // of switching the entire scene at one exact clock tick.
            daylightFactor = smoothStep(-0.22f, 0.22f, sunElevation);
            nightFactor = 1f - daylightFactor;
            isNight = nightFactor > 0.5f;
            if (messageTime > 0f) messageTime = Math.max(0f, messageTime - dt);
        }

        private void updateCameraFollow(float dt, boolean moving, boolean running,
                                          float movementVelocityX, float movementVelocityZ) {
            if (!cameraWorldInitialized || dt <= 0f || tileW <= 0f || tileH <= 0f || h <= 0f) return;

            if (moving) {
                cameraIdleTime = 0f;
                // Move close to the corresponding screen edge, while retaining a full-sprite safety margin.
                float targetY = facingBackward ? -h * 0.30f : h * 0.40f;
                float spriteHeight = tileW * 1.58f;
                float footOffset = tileH * 0.05f;
                float safeTop = spriteHeight + 12f * density;
                float safeBottom = h - 12f * density;
                float minOffset = safeTop - h * 0.5f - footOffset;
                float maxOffset = safeBottom - h * 0.5f - footOffset;
                targetY = Math.max(minOffset, Math.min(maxOffset, targetY));

                cameraAnchorOffsetY = smoothDamp(cameraAnchorOffsetY, targetY,
                        dt, 0.14f, true);
                cameraAnchorOffsetX = 0f;
                cameraAnchorVelocityX = 0f;
            } else {
                if (cameraWasMoving) {
                    cameraAnchorVelocity = 0f;
                    cameraAnchorVelocityX = 0f;
                }
                cameraIdleTime += dt;
                if (cameraIdleTime >= 3f) {
                    cameraAnchorOffsetY = smoothDamp(cameraAnchorOffsetY, 0f,
                            dt, 0.14f, true);
                    cameraAnchorOffsetX = smoothDamp(cameraAnchorOffsetX, 0f,
                            dt, 0.14f, false);
                }
            }
            cameraWasMoving = moving;

            // Invert the active isometric projection to preserve the requested screen-space anchor.
            float angle = -cameraStep * ((float) Math.PI / 4f);
            float cos = (float) Math.cos(angle);
            float sin = (float) Math.sin(angle);
            float a = (cos - sin) * tileW * 0.5f;
            float b = (-sin - cos) * tileW * 0.5f;
            float c = (cos + sin) * tileH * 0.5f;
            float d = (cos - sin) * tileH * 0.5f;
            float determinant = a * d - b * c;
            if (Math.abs(determinant) < 0.0001f) return;

            float worldOffsetX = (d * cameraAnchorOffsetX - b * cameraAnchorOffsetY) / determinant;
            float worldOffsetZ = (-c * cameraAnchorOffsetX + a * cameraAnchorOffsetY) / determinant;
            cameraWorldX = px - worldOffsetX;
            cameraWorldZ = pz - worldOffsetZ;
        }

        private float smoothDamp(float current, float target, float dt, float smoothTime,
                                 boolean verticalAxis) {
            float omega = 2f / Math.max(0.01f, smoothTime);
            float x = omega * dt;
            float exp = 1f / (1f + x + 0.48f * x * x + 0.235f * x * x * x);
            float velocity = verticalAxis ? cameraAnchorVelocity : cameraAnchorVelocityX;
            float change = current - target;
            float temp = (velocity + omega * change) * dt;
            float nextVelocity = (velocity - omega * temp) * exp;
            float result = target + (change + temp) * exp;
            if (verticalAxis) cameraAnchorVelocity = nextVelocity;
            else cameraAnchorVelocityX = nextVelocity;
            return result;
        }
        private void toggleFacingDirection() {
            boolean toBackward = !facingBackward;
            float currentFrame = faceTurnActive ? faceTurnFramePosition() :
                    (cameraFront ? 11f : 0f);
            float currentAimOffset;
            if (faceTurnActive && faceTurnChangesDirection) {
                float p = Math.min(1f, faceTurnElapsed / faceTurnDuration);
                p = p * p * (3f - 2f * p);
                currentAimOffset = faceTurnFromAimOffset +
                        (faceTurnToAimOffset - faceTurnFromAimOffset) * p;
            } else {
                currentAimOffset = facingBackward ? 4f : 0f;
            }
            facingBackward = toBackward;
            // The camera stays in place; its front/rear relation to the character flips.
            cameraFront = !cameraFront;
            faceTurnFromFrame = currentFrame;
            faceTurnToFrame = cameraFront ? 11f : 0f;
            faceTurnElapsed = 0f;
            faceTurnDuration = 0.48f;
            faceTurnActive = Math.abs(faceTurnToFrame - currentFrame) > 0.25f;
            faceTurnChangesDirection = faceTurnActive;
            faceTurnFromAimOffset = currentAimOffset;
            faceTurnToAimOffset = toBackward ? 4f : 0f;
            sideTurnActive = false;
            sideTurnUsesMovementSheet = false;
            messageTime = 0f;
        }

        private void turn(int direction) {
            if (faceTurnActive && faceTurnChangesDirection) return;
            int headingDirection = facingBackward ? -direction : direction;
            heading = Math.floorMod(heading + headingDirection, 8);
            cameraFrom = cameraStep;
            cameraTarget += headingDirection;
            cameraAnim = 0f;
            float turnDuration = rotationDuration(Math.abs(headingTargetStep + headingDirection - headingStep));
            boolean turningWhileMoving = walkHeld || runHeld;
            cameraAnimDuration = turnDuration;
            cameraAnimDelayRemaining = turningWhileMoving ? 0f : 0.10f;
            headingFromStep = headingStep;
            headingTargetStep += headingDirection;
            headingAnim = 0f;
            headingAnimDuration = turnDuration;
            sideTurnDirection = direction;
            lastTurnDirection = direction;
            sideTurnElapsed = 0f;
            sideTurnFrame = 0;
            sideTurnCycles = 1;
            sideTurnUsesRunSheet = runHeld;
            boolean movingTurn = walkHeld || runHeld;
            sideTurnUsesFrontSheet = cameraFront;
            boolean hasTurnSheet = sideTurnUsesFrontSheet ?
                    (sideTurnUsesRunSheet ? runTurnFrontFrames != null : walkTurnFrontFrames != null) :
                    (sideTurnUsesRunSheet ? runTurnFrames != null : walkTurnFrames != null);
            sideTurnUsesMovementSheet = movingTurn && hasTurnSheet;
            sideTurnDuration = sideTurnUsesMovementSheet ?
                    (sideTurnUsesRunSheet ? 0.34f : 0.38f) : 0.38f;
            sideTurnActive = true;
            boolean faceTowardCamera = cameraFront;
            sideTurnStartFrame = faceTowardCamera ? 11 : 0;
            sideTurnMiddleFrame = faceTowardCamera ? 9 : 2;
            int facingHeading = Math.floorMod(heading + (facingBackward ? 4 : 0), 8);
            messageTime = 0f;
        }

        private float rotationDuration(float steps) {
            return 0.36f + 0.05f * Math.max(0f, steps - 1f);
        }

        private float faceTurnFramePosition() {
            float t = Math.min(1f, faceTurnElapsed / faceTurnDuration);
            t = t * t * (3f - 2f * t);
            return faceTurnFromFrame + (faceTurnToFrame - faceTurnFromFrame) * t;
        }

        private void turnAround() {
            if (faceTurnActive && faceTurnChangesDirection) return;

            // Reuse the directional side-turn animation in four consecutive 45-degree cycles.
            // The last selected turn direction is retained; clockwise is the initial default.
            // Reverse movement rotates heading with the opposite sign; mirror the
            // turn animation direction so the sprite follows the actual rotation.
            int direction = facingBackward ? -lastTurnDirection : lastTurnDirection;
            boolean movingTurn = walkHeld || runHeld;
            heading = Math.floorMod(heading + direction * 4, 8);
            cameraFrom = cameraStep;
            cameraTarget += direction * 4f;
            cameraAnim = 0f;
            float turnDuration = rotationDuration(4f);
            cameraAnimDuration = turnDuration;
            cameraAnimDelayRemaining = movingTurn ? 0f : 0.10f;
            headingFromStep = headingStep;
            headingTargetStep += direction * 4f;
            headingAnim = 0f;
            headingAnimDuration = turnDuration;

            turnAroundActive = false;
            sideTurnDirection = direction;
            sideTurnElapsed = 0f;
            sideTurnFrame = 0;
            sideTurnCycles = 1;
            sideTurnUsesRunSheet = runHeld;
            sideTurnUsesFrontSheet = cameraFront;
            boolean hasMovementTurnSheet = sideTurnUsesFrontSheet ?
                    (sideTurnUsesRunSheet ? runTurnFrontFrames != null : walkTurnFrontFrames != null) :
                    (sideTurnUsesRunSheet ? runTurnFrames != null : walkTurnFrames != null);
            sideTurnUsesMovementSheet = movingTurn && hasMovementTurnSheet;
            sideTurnDuration = turnDuration;
            sideTurnActive = turnSheet != null && turnFrames != null || sideTurnUsesMovementSheet;
            sideTurnStartFrame = cameraFront ? 11 : 0;
            sideTurnMiddleFrame = cameraFront ? 9 : 2;

            faceTurnActive = false;
            faceTurnChangesDirection = false;
            messageTime = 0f;
        }
        private void drawWorld(Canvas c) {
            paint.setStyle(Paint.Style.FILL);
            paint.setColor(Color.rgb(77, 116, 66));
            c.drawColor(Color.rgb(77, 116, 66));

            int radius = Math.min(12, Math.max(8,
                    (int) Math.ceil(Math.max(w, h) / Math.max(1f, tileW) * 0.55f) + 2));
            int gx0 = (int) Math.floor(px);
            int gz0 = (int) Math.floor(pz);

            visibleTileCount = 0;
            paint.setStrokeWidth(Math.max(0.65f, density * 0.55f));
            float marginX = tileW * 0.55f;
            float marginY = tileH * 0.60f;
            for (int gx = gx0 - radius; gx <= gx0 + radius; gx++) {
                for (int gz = gz0 - radius; gz <= gz0 + radius; gz++) {
                    float x = gx, z = gz;
                    float centerTileX = projectX(x, z);
                    float centerTileY = projectY(x, z);
                    // The iteration region is deliberately conservative; reject diamonds
                    // outside the viewport before building paths or issuing Canvas calls.
                    if (centerTileX + marginX < 0f || centerTileX - marginX > w ||
                            centerTileY + marginY < 0f || centerTileY - marginY > h) continue;

                    visibleTileCount++;
                    float nx = projectX(x, z - 0.5f), ny = projectY(x, z - 0.5f);
                    float ex = projectX(x + 0.5f, z), ey = projectY(x + 0.5f, z);
                    float sx = projectX(x, z + 0.5f), sy = projectY(x, z + 0.5f);
                    float wx = projectX(x - 0.5f, z), wy = projectY(x - 0.5f, z);

                    shape.reset();
                    shape.moveTo(nx, ny);
                    shape.lineTo(ex, ey);
                    shape.lineTo(sx, sy);
                    shape.lineTo(wx, wy);
                    shape.close();

                    int seed = hash(gx, gz);
                    boolean sidewalkTile = isSidewalk(gx, gz);
                    boolean pathTile = isPath(gx, gz) || sidewalkTile;
                    if (sidewalkTile) {
                        int tone = Math.floorMod(seed, 4);
                        paint.setColor(tone == 0 ? Color.rgb(151, 150, 140) :
                                tone == 1 ? Color.rgb(163, 161, 151) :
                                tone == 2 ? Color.rgb(143, 143, 136) : Color.rgb(157, 156, 146));
                    } else if (pathTile) {
                        int tone = Math.floorMod(seed, 4);
                        paint.setColor(tone == 0 ? Color.rgb(154, 126, 83) :
                                tone == 1 ? Color.rgb(165, 137, 91) :
                                tone == 2 ? Color.rgb(145, 119, 80) : Color.rgb(158, 131, 88));
                    } else {
                        int tone = Math.floorMod(seed, 5);
                        paint.setColor(tone == 0 ? Color.rgb(83, 127, 67) :
                                tone == 1 ? Color.rgb(88, 132, 71) :
                                tone == 2 ? Color.rgb(79, 119, 64) :
                                tone == 3 ? Color.rgb(92, 135, 74) : Color.rgb(85, 124, 68));
                    }
                    paint.setStyle(Paint.Style.FILL);
                    c.drawPath(shape, paint);
                    // No visible benefit from outlining every grass diamond;
                    // keep the secondary stroked path only for road tiles.
                    if (pathTile) {
                        paint.setColor(Color.argb(sidewalkTile ? 34 : 22, 24, 48, 31));
                        paint.setStyle(Paint.Style.STROKE);
                        c.drawPath(shape, paint);
                        paint.setStyle(Paint.Style.FILL);
                        if (!sidewalkTile && Math.floorMod(seed, 7) == 2) {
                            drawGroundDetail(c, centerTileX, centerTileY, seed, true);
                        }
                    } else if (Math.floorMod(seed, 9) == 3) {
                        drawGroundDetail(c, centerTileX, centerTileY, seed, false);
                    }

                    if (!pathTile && Math.floorMod(hash(gx + 103, gz - 71), 57) == 4) {
                        drawFlower(c, centerTileX, centerTileY, seed);
                    }
                }
            }
            // Cast shadows belong to the ground plane and must be rendered before
            // depth-sorted walls, roofs, vegetation and the player.
            drawBuildingShadows(c);
            drawEntities(c, radius, gx0, gz0);
        }

        private void drawDayNightLighting(Canvas c) {
            if (daylightFactor > 0.005f) {
                float twilight = 1f - Math.min(1f, Math.abs(daylightFactor - 0.5f) * 2f);
                int alpha = Math.round(3f + daylightFactor * 5f + twilight * 5f);
                int green = Math.round(211f + daylightFactor * 22f);
                int blue = Math.round(157f + daylightFactor * 63f);
                lightPaint.setShader(null);
                lightPaint.setXfermode(null);
                lightPaint.setStyle(Paint.Style.FILL);
                lightPaint.setColor(Color.argb(alpha, 255, green, blue));
                c.drawRect(0f, 0f, w, h, lightPaint);
            }
            if (nightFactor > 0.005f) drawNightLighting(c);
        }

        private void drawNightLighting(Canvas c) {
            if (nightFactor <= 0.005f || w <= 0f || h <= 0f) return;

            int darknessAlpha = Math.max(0, Math.min(224, Math.round(224f * nightFactor)));
            lightPaint.setShader(null);
            lightPaint.setXfermode(null);
            lightPaint.setStyle(Paint.Style.FILL);
            lightPaint.setColor(Color.argb(darknessAlpha, 4, 7, 11));
            c.drawRect(0f, 0f, w, h, lightPaint);

            // Re-light the world after the ambient mask. Geometry is not
            // repainted here, so the light pass cannot erase night darkness.
            drawStreetLampIllumination(c);
            drawBuildingLocalLightOverlay(c);
            // Buildings stay beneath the ambient night mask; never repaint their
            // day-lit textures after darkness has been composited.
            if (!flashlightOn) return;

            float length = Math.min(h * 0.70f, tileW * 8.0f);
            float width = length * 0.30f;
            ensureLightShader(width, length);

            boolean moving = (walkHeld || runHeld) && !(faceTurnActive && faceTurnChangesDirection);
            float sway = moving ? (float) Math.sin(flashlightSwayPhase) * (runHeld ? 0.11f : 0.04f) : 0f;
            float angle = (flashlightAimStep - 1f) * ((float) Math.PI / 4f) + sway;
            float worldDx = (float) Math.sin(angle);
            float worldDz = -(float) Math.cos(angle);
            float screenDx = worldDx * projXX + worldDz * projXZ;
            float screenDy = worldDx * projYX + worldDz * projYZ;
            float screenLength = Math.max(0.001f, (float) Math.hypot(screenDx, screenDy));
            screenDx /= screenLength;
            screenDy /= screenLength;

            float handX = hasFlashlightHandPoint ? flashlightHandX : playerScreenX + tileW * 0.14f;
            float handY = hasFlashlightHandPoint ? flashlightHandY : playerScreenY - tileW * 0.54f;
            float originX = handX + screenDx * 3f * density;
            float originY = handY + screenDy * 3f * density;
            float rotation = (float) Math.toDegrees(Math.atan2(screenDy, screenDx)) - 90f;

            lightCone.reset();
            lightCone.moveTo(0f, 0f);
            lightCone.cubicTo(-width * 0.10f, length * 0.22f,
                    -width * 0.40f, length * 0.72f, -width, length);
            lightCone.quadTo(0f, length * 1.03f, width, length);
            lightCone.cubicTo(width * 0.40f, length * 0.72f,
                    width * 0.10f, length * 0.22f, 0f, 0f);
            lightCone.close();

            // SCREEN blending adds light to the rendered surfaces beneath the beam.
            // This replaces the costly full-screen saveLayer + DST_OUT cutout.
            c.save();
            c.translate(originX, originY);
            c.rotate(rotation);
            lightPaint.setXfermode(screenBlend);
            lightPaint.setShader(lightGlowShader);
            lightPaint.setAlpha(Math.round(220f * nightFactor));
            c.drawPath(lightCone, lightPaint);
            c.restore();

            // The soft hotspot is attached to the world floor, not the screen plane.
            float poolWorldDistance = 5.4f;
            drawProjectedGroundLight(c, px + worldDx * poolWorldDistance,
                    pz + worldDz * poolWorldDistance, 1.9f,
                    Math.round(150f * nightFactor));

            lightPaint.setXfermode(screenBlend);
            lightPaint.setShader(handGlowShader);
            lightPaint.setAlpha(Math.round(190f * nightFactor));
            c.drawCircle(handX, handY, 15f * density, lightPaint);
            lightPaint.setShader(null);
            lightPaint.setXfermode(null);
        }

        private void drawStreetLampIllumination(Canvas c) {
            if (nightFactor <= 0.01f) return;
            for (Lamp lamp : STREET_LAMPS) {
                float x = projectX(lamp.x, lamp.z);
                float y = projectY(lamp.x, lamp.z);
                float rx = tileW * 2.05f;
                float ry = tileH * 3.0f;
                if (x + rx < 0f || x - rx > w || y + ry < 0f || y - ry > h) continue;
                drawProjectedGroundLight(c, lamp.x, lamp.z, 3.0f,
                        Math.round(190f * nightFactor));
                float headX = x + tileW * 0.22f;
                float headY = y - tileW * lamp.height;
                drawLightPool(c, headX, headY, tileW * 0.25f, tileW * 0.22f,
                        0f, Math.round(220f * nightFactor));
            }

            // Warm window panes are re-lit after the ambient night overlay.
            for (Building b : BUILDINGS) {
                if (!buildingVisible(b)) continue;
                float ax = buildingCornerX(b, 0), az = buildingCornerZ(b, 0);
                float bx = buildingCornerX(b, 1), bz = buildingCornerZ(b, 1);
                float axp = projectX(ax, az), ayp = projectY(ax, az);
                float bxp = projectX(bx, bz), byp = projectY(bx, bz);
                float wallHeight = tileW * 1.55f * b.height;
                for (int j = 0; j < 2; j++) {
                    float t = j == 0 ? 0.18f : 0.82f;
                    float wx = axp + (bxp - axp) * t;
                    float wy = ayp + (byp - ayp) * t - wallHeight * 0.58f;
                    rounded.set(wx - tileW * 0.085f, wy - tileW * 0.075f,
                            wx + tileW * 0.085f, wy + tileW * 0.075f);
                    lightPoolPaint.setShader(null);
                    lightPoolPaint.setXfermode(screenBlend);
                    lightPoolPaint.setColor(Color.argb(Math.round(175f * nightFactor),
                            255, 183, 111));
                    c.drawRoundRect(rounded, tileW * 0.025f, tileW * 0.025f, lightPoolPaint);
                    drawLightPool(c, wx, wy, tileW * 0.24f, tileW * 0.19f,
                            0f, Math.round(90f * nightFactor));
                }
            }
            lightPoolPaint.setShader(null);
            lightPoolPaint.setXfermode(null);
        }

        private void drawLightPool(Canvas c, float x, float y, float radiusX, float radiusY,
                                   float rotation, int alpha) {
            if (alpha <= 0 || radiusX <= 0f || radiusY <= 0f) return;
            c.save();
            c.translate(x, y);
            if (rotation != 0f) c.rotate(rotation);
            c.scale(radiusX, radiusY);
            lightPoolPaint.setShader(lightPoolShader);
            lightPoolPaint.setXfermode(screenBlend);
            lightPoolPaint.setAlpha(Math.min(255, alpha));
            lightPoolPaint.setStyle(Paint.Style.FILL);
            c.drawCircle(0f, 0f, 1f, lightPoolPaint);
            c.restore();
            lightPoolPaint.setShader(null);
            lightPoolPaint.setXfermode(null);
        }

        private void ensureLightShader(float width, float length) {
            if (lightGlowShader != null && handGlowShader != null &&
                    Math.abs(lightShaderWidth - width) < 1f &&
                    Math.abs(lightShaderLength - length) < 1f) return;

            int[] glowDistanceColors = {
                    Color.argb(170, 255, 221, 157),
                    Color.argb(112, 255, 213, 147),
                    Color.argb(62, 255, 198, 128),
                    Color.argb(18, 255, 181, 105),
                    Color.TRANSPARENT
            };
            float[] glowDistanceStops = {0f, 0.18f, 0.44f, 0.74f, 1f};
            Shader glowDistance = new LinearGradient(0f, 0f, 0f, length,
                    glowDistanceColors, glowDistanceStops, Shader.TileMode.CLAMP);
            int[] glowSideColors = {
                    Color.TRANSPARENT,
                    Color.argb(48, 255, 225, 176),
                    Color.argb(125, 255, 224, 170),
                    Color.argb(125, 255, 224, 170),
                    Color.argb(48, 255, 225, 176),
                    Color.TRANSPARENT
            };
            float[] sideStops = {0f, 0.10f, 0.25f, 0.75f, 0.90f, 1f};
            Shader glowAcross = new LinearGradient(-width, 0f, width, 0f,
                    glowSideColors, sideStops, Shader.TileMode.CLAMP);
            lightGlowShader = new ComposeShader(glowDistance, glowAcross, PorterDuff.Mode.MULTIPLY);
            handGlowShader = new RadialGradient(0f, 0f, 15f * density,
                    new int[] { Color.argb(175, 255, 221, 155), Color.argb(72, 255, 190, 110), Color.TRANSPARENT },
                    new float[] { 0f, 0.32f, 1f }, Shader.TileMode.CLAMP);
            lightShaderWidth = width;
            lightShaderLength = length;
        }

        private void drawProjectedGroundLight(Canvas c, float worldX, float worldZ,
                                               float worldRadius, int alpha) {
            if (alpha <= 0 || worldRadius <= 0f) return;
            float screenX = projectX(worldX, worldZ);
            float screenY = projectY(worldX, worldZ);
            // Project a world-space circle through the active isometric camera basis.
            groundLightMatrixValues[0] = projXX * worldRadius;
            groundLightMatrixValues[1] = projXZ * worldRadius;
            groundLightMatrixValues[2] = screenX;
            groundLightMatrixValues[3] = projYX * worldRadius;
            groundLightMatrixValues[4] = projYZ * worldRadius;
            groundLightMatrixValues[5] = screenY;
            groundLightMatrixValues[6] = 0f;
            groundLightMatrixValues[7] = 0f;
            groundLightMatrixValues[8] = 1f;
            groundLightMatrix.setValues(groundLightMatrixValues);
            c.save();
            c.concat(groundLightMatrix);
            lightPoolPaint.setShader(lightPoolShader);
            lightPoolPaint.setXfermode(screenBlend);
            lightPoolPaint.setAlpha(Math.min(255, alpha));
            lightPoolPaint.setStyle(Paint.Style.FILL);
            c.drawCircle(0f, 0f, 1f, lightPoolPaint);
            c.restore();
            lightPoolPaint.setShader(null);
            lightPoolPaint.setXfermode(null);
        }

        private float localWallLight(float x, float z, float nx, float nz) {
            float intensity = 0f;
            for (Lamp lamp : STREET_LAMPS) {
                float dx = lamp.x - x, dz = lamp.z - z;
                float distance = (float) Math.sqrt(dx * dx + dz * dz + 0.35f * 0.35f);
                if (distance >= 4.6f) continue;
                float facing = Math.max(0f, (nx * dx + nz * dz) / Math.max(0.001f, distance));
                float falloff = 1f - distance / 4.6f;
                intensity += 0.62f * falloff * falloff * facing;
            }

            if (flashlightOn && nightFactor > 0.01f) {
                float dx = x - px, dz = z - pz;
                float distance = (float) Math.hypot(dx, dz);
                if (distance > 0.05f && distance < 8.5f) {
                    float angle = (flashlightAimStep - 1f) * ((float) Math.PI / 4f);
                    float forwardX = (float) Math.sin(angle);
                    float forwardZ = -(float) Math.cos(angle);
                    float beamDot = (dx * forwardX + dz * forwardZ) / distance;
                    float cone = smoothStep(0.78f, 0.94f, beamDot);
                    float facing = Math.max(0f, (nx * -dx + nz * -dz) / distance);
                    float falloff = 1f - distance / 8.5f;
                    intensity += 1.20f * cone * facing * falloff * falloff;
                }
            }
            return Math.min(1.0f, intensity) * nightFactor;
        }

        private void drawBuildingLocalLightOverlay(Canvas c) {
            lightPaint.setShader(null);
            lightPaint.setXfermode(screenBlend);
            lightPaint.setStyle(Paint.Style.FILL);
            for (Building b : BUILDINGS) {
                if (!buildingVisible(b)) continue;
                float wallHeight = tileW * 1.55f * b.height;
                for (int side = 0; side < 4; side++) {
                    int next = (side + 1) & 3;
                    float ax = buildingCornerX(b, side), az = buildingCornerZ(b, side);
                    float bx = buildingCornerX(b, next), bz = buildingCornerZ(b, next);
                    float nx, nz;
                    switch (side) {
                        case 0: nx = b.sinRotation; nz = -b.cosRotation; break;
                        case 1: nx = b.cosRotation; nz = b.sinRotation; break;
                        case 2: nx = -b.sinRotation; nz = b.cosRotation; break;
                        default: nx = -b.cosRotation; nz = -b.sinRotation; break;
                    }
                    float light = localWallLight((ax + bx) * 0.5f, (az + bz) * 0.5f, nx, nz);
                    if (light < 0.025f) continue;
                    float axp = projectX(ax, az), ayp = projectY(ax, az);
                    float bxp = projectX(bx, bz), byp = projectY(bx, bz);
                    shape.reset();
                    shape.moveTo(axp, ayp);
                    shape.lineTo(bxp, byp);
                    shape.lineTo(bxp, byp - wallHeight);
                    shape.lineTo(axp, ayp - wallHeight);
                    shape.close();
                    lightPaint.setColor(Color.argb(Math.min(142, Math.round(142f * light)),
                            255, 199, 137));
                    c.drawPath(shape, lightPaint);
                }
            }
            lightPaint.setXfermode(null);
        }

        private float sunSurfaceBrightness(float nx, float nz, float normalUp) {
            float solarPhase = (gameTimeHours - 6f) * ((float) Math.PI / 12f);
            float elevation = Math.max(0f, (float) Math.sin(solarPhase));
            float horizontal = (float) Math.sqrt(Math.max(0f, 1f - elevation * elevation));
            float diffuse = Math.max(0f,
                    (nx * sunScreenDx + nz * sunScreenDy) * horizontal + normalUp * elevation);
            return 0.72f + 0.09f * daylightFactor + 0.42f * daylightFactor * diffuse;
        }

        private int sunLitColor(int color, float nx, float nz, float normalUp) {
            float brightness = sunSurfaceBrightness(nx, nz, normalUp);
            int a = Color.alpha(color);
            int r = Math.min(255, Math.round(Color.red(color) * brightness));
            int g = Math.min(255, Math.round(Color.green(color) * brightness));
            int b = Math.min(255, Math.round(Color.blue(color) * brightness));
            return Color.argb(a, r, g, b);
        }

        private void addEntity(float x, float z, float depth, int kind, int seed) {
            Entity entity;
            if (entityPoolCursor < entityPool.size()) {
                entity = entityPool.get(entityPoolCursor);
            } else {
                entity = new Entity(x, z, depth, kind, seed);
                entityPool.add(entity);
            }
            entityPoolCursor++;
            entity.set(x, z, depth, kind, seed);
            entities.add(entity);
        }

        private boolean buildingVisible(Building b) {
            float sx = projectX(b.x, b.z);
            float sy = projectY(b.x, b.z);
            float halfWidth = tileW * (b.width + b.depth) * 0.55f + tileW * 0.35f;
            float halfHeight = tileH * (b.width + b.depth) * 0.55f +
                    tileW * (2.15f * b.height + 0.7f);
            return sx + halfWidth >= 0f && sx - halfWidth <= w &&
                    sy + halfHeight >= 0f && sy - halfHeight <= h;
        }

        private void drawEntities(Canvas c, int radius, int gx0, int gz0) {
            entities.clear();
            entityPoolCursor = 0;
            for (int gx = gx0 - radius; gx <= gx0 + radius; gx++) {
                for (int gz = gz0 - radius; gz <= gz0 + radius; gz++) {
                    float cellX = projectX(gx, gz);
                    float cellY = projectY(gx, gz);
                    if (cellX + tileW * 0.55f < 0f || cellX - tileW * 0.55f > w ||
                            cellY + tileW * 0.25f < 0f || cellY - tileW * 1.65f > h) continue;

                    int objectKind = cachedObjectKind(gx, gz);
                    if (objectKind == 1) {
                        float ox = offset(gx, gz, 0) * 0.27f;
                        float oz = offset(gx, gz, 1) * 0.27f;
                        float x = gx + ox, z = gz + oz;
                        float sx = projectX(x, z), sy = projectY(x, z);
                        addEntity(x, z, sy, 0, hash(gx, gz));
                    } else if (objectKind == 2) {
                        float x = gx + offset(gx, gz, 2) * 0.25f;
                        float z = gz + offset(gx, gz, 3) * 0.25f;
                        float sx = projectX(x, z), sy = projectY(x, z);
                        if (sx >= -tileW && sx <= w + tileW &&
                                sy >= -tileW && sy <= h + tileW * 0.5f) {
                            addEntity(x, z, sy, 1, hash(gz, gx));
                        }
                    }
                }
            }
            addBuildingWalls();
            addStreetLamps();
            addStreetFurniture();
            addEntity(px, pz, playerScreenY + tileH * 0.05f, 2, 0);
            Collections.sort(entities, DEPTH_ORDER);
            visibleEntityCount = entities.size();
            for (Entity entity : entities) {
                if (entity.kind == 0) drawTree(c, projectX(entity.x, entity.z), entity.depth, entity.seed);
                else if (entity.kind == 1) drawRock(c, projectX(entity.x, entity.z), entity.depth, entity.seed);
                else if (entity.kind == 3) drawBuildingWall(c, entity.seed);
                else if (entity.kind == 4) drawBuildingRoof(c, entity.seed);
                else if (entity.kind == 6) drawBuildingFoundation(c, entity.seed);
                else if (entity.kind == 7) drawStreetLamp(c, entity.seed);
                else if (entity.kind == 8) drawBench(c, entity.x, entity.z);
                else if (entity.kind == 9) drawPlanter(c, entity.x, entity.z);
                else if (entity.kind == 10) drawTrashBin(c, entity.x, entity.z);
                else if (entity.kind == 11) drawWayfindingSign(c, entity.x, entity.z);
                else drawPlayer(c);
            }
        }

        private void addBuildingWalls() {
            for (int index = 0; index < BUILDINGS.length; index++) {
                Building b = BUILDINGS[index];
                if (!buildingVisible(b)) continue;
                for (int side = 0; side < 4; side++) {
                    int next = (side + 1) & 3;
                    float ax = buildingCornerX(b, side), az = buildingCornerZ(b, side);
                    float bx = buildingCornerX(b, next), bz = buildingCornerZ(b, next);
                    float mx = (ax + bx) * 0.5f, mz = (az + bz) * 0.5f;
                    // A wall spans a depth interval. Sort it by its closest
                    // ground edge rather than its midpoint, otherwise a nearby
                    // hero can be painted behind the whole facade.
                    float axScreen = projectX(ax, az), bxScreen = projectX(bx, bz);
                    float ayScreen = projectY(ax, az), byScreen = projectY(bx, bz);
                    float wallDepth = Math.max(ayScreen, byScreen);
                    // When the hero overlaps this facade in screen X, compare
                    // against the matching point along the wall instead of its
                    // farthest endpoint. This prevents diagonal-edge pop-through.
                    if (Math.abs(bxScreen - axScreen) > 0.001f &&
                            playerScreenX >= Math.min(axScreen, bxScreen) &&
                            playerScreenX <= Math.max(axScreen, bxScreen)) {
                        float t = (playerScreenX - axScreen) / (bxScreen - axScreen);
                        t = Math.max(0f, Math.min(1f, t));
                        wallDepth = ayScreen + (byScreen - ayScreen) * t;
                    } else if (Math.abs(bxScreen - axScreen) <= 0.001f &&
                            Math.abs(playerScreenX - axScreen) <= tileW * 0.18f &&
                            playerScreenY >= Math.min(ayScreen, byScreen) - tileH * 0.25f &&
                            playerScreenY <= Math.max(ayScreen, byScreen) + tileH * 0.25f) {
                        // At camera angles where the wall edge projects to a
                        // vertical line, screen-X interpolation is undefined.
                        // Resolve the overlap at the hero's actual foot depth.
                        wallDepth = playerScreenY - tileH * 0.01f;
                    }
                    addEntity(mx, mz, wallDepth + 0.005f, 3, index * 4 + side);
                }
                float farDepth = Float.POSITIVE_INFINITY;
                float nearDepth = Float.NEGATIVE_INFINITY;
                for (int corner = 0; corner < 4; corner++) {
                    float cornerDepth = projectY(buildingCornerX(b, corner), buildingCornerZ(b, corner));
                    farDepth = Math.min(farDepth, cornerDepth);
                    nearDepth = Math.max(nearDepth, cornerDepth);
                }
                // The footprint belongs behind actors; the roof is sorted by
                // the nearest ground edge so it cannot swallow a hero beside it.
                addEntity(b.x, b.z, farDepth - 0.02f, 6, index);
                // The roof is a broad upper silhouette. Use the footprint's
                // center depth; the individual wall faces handle near-edge occlusion.
                addEntity(b.x, b.z, projectY(b.x, b.z), 4, index);
            }
        }

        private void addStreetLamps() {
            for (int i = 0; i < STREET_LAMPS.length; i++) {
                Lamp lamp = STREET_LAMPS[i];
                float sx = projectX(lamp.x, lamp.z);
                float sy = projectY(lamp.x, lamp.z);
                if (sx < -tileW || sx > w + tileW || sy < -tileW * 2f || sy > h + tileH) continue;
                addEntity(lamp.x, lamp.z, sy, 7, i);
            }
        }

        private void addStreetFurniture() {
            addFurnitureEntity(-7.5f,-2.42f,8,0);
            addFurnitureEntity(7.5f,2.42f,8,1);
            addFurnitureEntity(-13.0f,-2.42f,9,0);
            addFurnitureEntity(13.0f,2.42f,9,1);
            addFurnitureEntity(-3.8f,-2.46f,10,0);
            addFurnitureEntity(3.8f,2.46f,10,1);
            addFurnitureEntity(-18.0f,-2.46f,11,0);
            addFurnitureEntity(18.0f,2.46f,11,1);
        }

        private void addFurnitureEntity(float x,float z,int kind,int seed) {
            float sx=projectX(x,z), sy=projectY(x,z);
            if (sx < -tileW || sx > w + tileW || sy < -tileW*2f || sy > h + tileH) return;
            addEntity(x,z,sy,kind,seed);
        }

        private void drawBench(Canvas c,float worldX,float worldZ) {
            float x=projectX(worldX,worldZ), base=projectY(worldX,worldZ), u=tileW;
            drawSoftShadow(c,x,base+tileH*0.03f,u*0.52f,tileH*0.17f,125);
            paint.setStyle(Paint.Style.FILL);
            paint.setColor(Color.rgb(45,49,48));
            float leg=Math.max(2f*density,u*0.055f);
            c.drawRect(x-u*0.30f,base-u*0.34f,x-u*0.30f+leg,base-u*0.03f,paint);
            c.drawRect(x+u*0.25f,base-u*0.34f,x+u*0.25f+leg,base-u*0.03f,paint);
            paint.setColor(Color.rgb(126,78,44));
            rounded.set(x-u*0.52f,base-u*0.43f,x+u*0.52f,base-u*0.29f);
            c.drawRoundRect(rounded,u*0.04f,u*0.04f,paint);
            paint.setColor(Color.rgb(105,64,38));
            rounded.set(x-u*0.50f,base-u*0.83f,x+u*0.50f,base-u*0.47f);
            c.drawRoundRect(rounded,u*0.04f,u*0.04f,paint);
            paint.setColor(Color.argb(90,245,205,142));
            c.drawLine(x-u*0.40f,base-u*0.75f,x+u*0.40f,base-u*0.75f,paint);
        }

        private void drawPlanter(Canvas c,float worldX,float worldZ) {
            float x=projectX(worldX,worldZ), base=projectY(worldX,worldZ), u=tileW;
            drawSoftShadow(c,x,base+tileH*0.03f,u*0.48f,tileH*0.16f,105);
            paint.setStyle(Paint.Style.FILL);
            paint.setColor(Color.rgb(119,112,100));
            rounded.set(x-u*0.48f,base-u*0.43f,x+u*0.48f,base-u*0.04f);
            c.drawRoundRect(rounded,u*0.08f,u*0.08f,paint);
            paint.setColor(Color.rgb(69,104,54));
            c.drawCircle(x-u*0.20f,base-u*0.58f,u*0.22f,paint);
            c.drawCircle(x+u*0.18f,base-u*0.60f,u*0.23f,paint);
            c.drawCircle(x,base-u*0.73f,u*0.20f,paint);
            paint.setColor(Color.rgb(221,177,135));
            c.drawCircle(x-u*0.12f,base-u*0.78f,u*0.06f,paint);
            paint.setColor(Color.rgb(207,147,177));
            c.drawCircle(x+u*0.18f,base-u*0.75f,u*0.06f,paint);
        }

        private void drawTrashBin(Canvas c,float worldX,float worldZ) {
            float x=projectX(worldX,worldZ), base=projectY(worldX,worldZ), u=tileW;
            drawSoftShadow(c,x,base+tileH*0.03f,u*0.20f,tileH*0.10f,100);
            paint.setStyle(Paint.Style.FILL);
            paint.setColor(Color.rgb(59,75,73));
            rounded.set(x-u*0.16f,base-u*0.58f,x+u*0.16f,base-u*0.04f);
            c.drawRoundRect(rounded,u*0.045f,u*0.045f,paint);
            paint.setColor(Color.rgb(37,52,51));
            rounded.set(x-u*0.19f,base-u*0.62f,x+u*0.19f,base-u*0.54f);
            c.drawRoundRect(rounded,u*0.035f,u*0.035f,paint);
            paint.setColor(Color.argb(125,188,199,181));
            c.drawRect(x-u*0.08f,base-u*0.45f,x+u*0.08f,base-u*0.41f,paint);
        }

        private void drawWayfindingSign(Canvas c,float worldX,float worldZ) {
            float x=projectX(worldX,worldZ), base=projectY(worldX,worldZ), u=tileW;
            paint.setStyle(Paint.Style.FILL);
            paint.setColor(Color.rgb(52,59,55));
            paint.setStrokeWidth(Math.max(2f*density,u*0.055f));
            c.drawLine(x,base,x,base-u*1.18f,paint);
            paint.setColor(Color.rgb(43,73,70));
            rounded.set(x-u*0.40f,base-u*1.47f,x+u*0.40f,base-u*0.93f);
            c.drawRoundRect(rounded,u*0.045f,u*0.045f,paint);
            paint.setColor(Color.rgb(224,213,185));
            rounded.set(x-u*0.34f,base-u*1.41f,x+u*0.34f,base-u*0.99f);
            c.drawRoundRect(rounded,u*0.025f,u*0.025f,paint);
            paint.setColor(Color.rgb(99,65,42));
            c.drawRect(x-u*0.23f,base-u*1.30f,x+u*0.20f,base-u*1.25f,paint);
            c.drawRect(x-u*0.23f,base-u*1.16f,x+u*0.10f,base-u*1.11f,paint);
        }

        private void drawStreetLamp(Canvas c, int index) {
            Lamp lamp = STREET_LAMPS[index];
            float x = projectX(lamp.x, lamp.z);
            float base = projectY(lamp.x, lamp.z);
            float height = tileW * lamp.height;
            float poleWidth = Math.max(2f * density, tileW * 0.045f);
            drawSoftShadow(c, x + tileW * 0.10f, base + tileH * 0.04f,
                    tileW * 0.26f, tileH * 0.12f, 125);

            paint.setStyle(Paint.Style.FILL);
            paint.setColor(Color.rgb(45, 48, 45));
            rounded.set(x - poleWidth * 0.55f, base - height, x + poleWidth * 0.55f, base);
            c.drawRoundRect(rounded, poleWidth * 0.4f, poleWidth * 0.4f, paint);
            paint.setColor(Color.rgb(72, 73, 65));
            c.drawCircle(x, base - height, poleWidth * 1.45f, paint);
            paint.setStrokeWidth(poleWidth * 1.25f);
            paint.setStrokeCap(Paint.Cap.ROUND);
            paint.setColor(Color.rgb(48, 51, 47));
            c.drawLine(x, base - height, x + tileW * 0.20f,
                    base - height - tileW * 0.06f, paint);
            rounded.set(x + tileW * 0.10f, base - height - tileW * 0.18f,
                    x + tileW * 0.36f, base - height - tileW * 0.04f);
            paint.setColor(nightFactor > 0.16f ? Color.rgb(255, 210, 139) : Color.rgb(105, 109, 95));
            c.drawRoundRect(rounded, tileW * 0.06f, tileW * 0.06f, paint);
            paint.setColor(Color.rgb(64, 65, 56));
            paint.setStyle(Paint.Style.STROKE);
            paint.setStrokeWidth(Math.max(1f, density));
            c.drawRoundRect(rounded, tileW * 0.06f, tileW * 0.06f, paint);
            paint.setStyle(Paint.Style.FILL);
        }

        private float buildingCornerX(Building b, int corner) { return b.cornerX[corner]; }

        private float buildingCornerZ(Building b, int corner) { return b.cornerZ[corner]; }

        private void drawBuildingFoundation(Canvas c, int index) {
            Building b = BUILDINGS[index];
            shape.reset();
            for (int i = 0; i < 4; i++) {
                float worldX = buildingCornerX(b, i), worldZ = buildingCornerZ(b, i);
                float x = projectX(worldX, worldZ);
                float y = projectY(worldX, worldZ);
                if (i == 0) shape.moveTo(x, y); else shape.lineTo(x, y);
            }
            shape.close();
            paint.setStyle(Paint.Style.FILL);
            paint.setColor(Color.rgb(105, 91, 68));
            c.drawPath(shape, paint);
            paint.setStyle(Paint.Style.STROKE);
            paint.setStrokeWidth(Math.max(1f, density));
            paint.setColor(Color.rgb(65, 54, 42));
            c.drawPath(shape, paint);
            paint.setStyle(Paint.Style.FILL);
        }

        private void drawBuildingWall(Canvas c, int encodedSide) {
            int buildingIndex = encodedSide / 4;
            int side = encodedSide % 4;
            Building b = BUILDINGS[buildingIndex];
            int next = (side + 1) & 3;
            float ax = buildingCornerX(b, side), az = buildingCornerZ(b, side);
            float bx = buildingCornerX(b, next), bz = buildingCornerZ(b, next);
            float wallHeight = tileW * 1.55f * b.height;
            float axp = projectX(ax, az), ayp = projectY(ax, az);
            float bxp = projectX(bx, bz), byp = projectY(bx, bz);

            // A wall is an affine parallelogram in isometric projection. Its
            // doors, windows and trim are rasterized once into a reusable texture.
            float nx, nz;
            switch (side) {
                case 0: nx = b.sinRotation; nz = -b.cosRotation; break;
                case 1: nx = b.cosRotation; nz = b.sinRotation; break;
                case 2: nx = -b.sinRotation; nz = b.cosRotation; break;
                default: nx = -b.cosRotation; nz = -b.sinRotation; break;
            }
            float brightness = sunSurfaceBrightness(nx, nz, 0f);
            int shade = Math.max(0, Math.min(6, Math.round((brightness - 0.72f) / 0.09f)));
            Bitmap texture = wallTextureCache[b.style][side];
            float texW = texture.getWidth(), texH = texture.getHeight();
            wallTextureMatrixValues[0] = (bxp - axp) / texW;
            wallTextureMatrixValues[1] = 0f;
            wallTextureMatrixValues[2] = axp;
            wallTextureMatrixValues[3] = (byp - ayp) / texW;
            wallTextureMatrixValues[4] = -wallHeight / texH;
            wallTextureMatrixValues[5] = ayp;
            wallTextureMatrixValues[6] = 0f;
            wallTextureMatrixValues[7] = 0f;
            wallTextureMatrixValues[8] = 1f;
            wallTextureMatrix.setValues(wallTextureMatrixValues);
            c.save();
            c.concat(wallTextureMatrix);
            c.drawBitmap(texture, 0f, 0f, wallShadePaints[shade]);
            c.restore();
        }

        private Bitmap createWallTexture(int style, int side) {
            final int width = 160, height = 224;
            Bitmap bitmap = Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888);
            Canvas c = new Canvas(bitmap);
            Paint p = new Paint(Paint.ANTI_ALIAS_FLAG);
            p.setStyle(Paint.Style.FILL);
            p.setColor(STYLE_WALL_COLORS[style][side]);
            c.drawRect(0f, 0f, width, height, p);

            p.setStyle(Paint.Style.STROKE);
            p.setStrokeWidth(3f);
            p.setColor(Color.rgb(75, 61, 48));
            c.drawRect(1.5f, 1.5f, width - 1.5f, height - 1.5f, p);
            p.setStrokeWidth(1.35f);
            if (style == 0) {
                // Painted timber boards with slightly irregular seams.
                p.setColor(Color.argb(52, 55, 43, 34));
                for (int row = 1; row < 11; row++) {
                    float y = row * height / 11f;
                    c.drawLine(2f, y, width - 2f, y, p);
                }
                p.setStrokeWidth(2f);
                p.setColor(Color.argb(34, 240, 219, 183));
                for (int x = 24; x < width; x += 44) c.drawLine(x, 3f, x, height - 3f, p);
            } else if (style == 1) {
                // Offset brick courses and mortar joints.
                p.setColor(Color.argb(66, 55, 43, 34));
                for (int row = 1; row < 8; row++) {
                    float y = row * height / 8f;
                    c.drawLine(2f, y, width - 2f, y, p);
                    float offset = (row & 1) == 0 ? 0f : 25f;
                    for (float x = offset + 20f; x < width; x += 48f) {
                        c.drawLine(x, y - height / 16f, x, y + height / 16f, p);
                    }
                }
            } else if (style == 2) {
                // Weathered stucco: low-contrast patches baked into the bitmap.
                p.setStyle(Paint.Style.FILL);
                for (int row = 0; row < 7; row++) {
                    for (int col = 0; col < 5; col++) {
                        int tone = Math.floorMod(row * 37 + col * 19 + side * 11, 5);
                        if (tone == 0 || tone == 3) {
                            p.setColor(Color.argb(13 + tone * 2, 67, 51, 38));
                            float x = 8f + col * 31f + (row % 2) * 9f;
                            float y = 8f + row * 29f;
                            c.drawRoundRect(x, y, x + 16f + tone, y + 7f + tone,
                                    3f, 3f, p);
                        }
                    }
                }
                p.setStyle(Paint.Style.STROKE);
                p.setStrokeWidth(1.2f);
                p.setColor(Color.argb(42, 62, 49, 38));
                for (int row = 1; row <= 3; row++) {
                    float y = height * row / 4f;
                    c.drawLine(2f, y, width - 2f, y, p);
                }
            } else {
                // Dark half-timber framing over a lighter plaster face.
                p.setColor(Color.argb(92, 62, 43, 31));
                p.setStrokeWidth(7f);
                c.drawLine(8f, 4f, 8f, height - 4f, p);
                c.drawLine(width - 8f, 4f, width - 8f, height - 4f, p);
                c.drawLine(width * 0.5f, 4f, width * 0.5f, height - 4f, p);
                c.drawLine(4f, height * 0.32f, width - 4f, height * 0.32f, p);
                c.drawLine(4f, height * 0.68f, width - 4f, height * 0.68f, p);
                p.setStrokeWidth(1.2f);
                p.setColor(Color.argb(35, 255, 238, 207));
                for (int row = 1; row <= 4; row++) {
                    float y = height * row / 5f;
                    c.drawLine(12f, y, width - 12f, y, p);
                }
            }
            p.setStyle(Paint.Style.FILL);

            int windowFill = style == 0 ? Color.rgb(91, 111, 105) :
                    style == 1 ? Color.rgb(102, 118, 111) :
                    style == 2 ? Color.rgb(94, 124, 132) : Color.rgb(105, 112, 123);
            int windowBorder = style == 3 ? Color.rgb(71, 65, 55) : Color.rgb(61, 49, 37);
            if (side == 0) {
                drawWallTexturePanel(c, p, 0.10f, 0.27f, 0.43f, 0.72f, width, height,
                        windowFill, windowBorder);
                drawWallTexturePanel(c, p, 0.73f, 0.27f, 0.90f, 0.72f, width, height,
                        windowFill, windowBorder);
                drawWallTexturePanel(c, p, 0.29f, 0.08f, 0.71f, 1.00f, width, height,
                        Color.rgb(53, 40, 30), Color.rgb(35, 27, 21));
                int doorColor = style == 0 ? Color.rgb(112, 67, 43) :
                        style == 1 ? Color.rgb(73, 78, 64) :
                        style == 2 ? Color.rgb(119, 77, 48) : Color.rgb(86, 64, 54);
                drawWallTexturePanel(c, p, 0.32f, 0.12f, 0.68f, 0.995f, width, height,
                        doorColor, Color.rgb(48, 34, 25));
                p.setColor(Color.rgb(225, 184, 104));
                c.drawCircle(width * 0.59f, height * 0.57f, 3.2f, p);
                if (style == 2) {
                    p.setColor(Color.rgb(115, 76, 48));
                    c.drawRect(width * 0.16f, height * 0.08f,
                            width * 0.84f, height * 0.21f, p);
                    p.setColor(Color.rgb(66, 48, 35));
                    c.drawLine(width * 0.14f, height * 0.21f,
                            width * 0.86f, height * 0.21f, p);
                }
            } else {
                float span = style == 1 ? 0.24f : 0.21f;
                drawWallTexturePanel(c, p, 0.17f, 0.28f, 0.17f + span, 0.54f,
                        width, height, windowFill, windowBorder);
                drawWallTexturePanel(c, p, 0.63f, 0.28f, 0.63f + span, 0.54f,
                        width, height, windowFill, windowBorder);
            }
            return bitmap;
        }

        private void drawWallTexturePanel(Canvas c, Paint p, float left, float top,
                                          float right, float bottom, int width, int height,
                                          int fill, int border) {
            float l = left * width, t = top * height;
            float r = right * width, b = bottom * height;
            p.setStyle(Paint.Style.FILL);
            p.setColor(border);
            c.drawRoundRect(l, t, r, b, 4f, 4f, p);
            p.setColor(fill);
            c.drawRoundRect(l + 2.5f, t + 2.5f, r - 2.5f, b - 2.5f, 2.5f, 2.5f, p);
            p.setStyle(Paint.Style.STROKE);
            p.setStrokeWidth(1.5f);
            p.setColor(Color.argb(100, 224, 218, 190));
            c.drawLine(l + 4f, t + 4f, r - 4f, t + 4f, p);
            p.setStyle(Paint.Style.FILL);
        }

        private void drawWallDetails(Canvas c, float ax, float ay, float bx, float by,
                                     float wallHeight, int side, int style) {
            int windowFill = style == 0 ? Color.rgb(91, 111, 105) :
                    style == 1 ? Color.rgb(102, 118, 111) :
                    style == 2 ? Color.rgb(94, 124, 132) : Color.rgb(105, 112, 123);
            int windowBorder = style == 3 ? Color.rgb(71, 65, 55) : Color.rgb(61, 49, 37);
            if (side == 0) {
                drawWallPanel(c, ax, ay, bx, by, 0.10f, 0.27f, 0.43f, 0.72f, wallHeight,
                        windowFill, windowBorder);
                drawWallPanel(c, ax, ay, bx, by, 0.73f, 0.90f, 0.43f, 0.72f, wallHeight,
                        windowFill, windowBorder);

                // Door opening/leaf now spans 36% of the facade instead of 17%.
                drawWallPanel(c, ax, ay, bx, by, 0.29f, 0.71f, 0f, 0.92f, wallHeight,
                        Color.rgb(53, 40, 30), Color.rgb(35, 27, 21));
                int doorColor = style == 0 ? Color.rgb(112, 67, 43) :
                        style == 1 ? Color.rgb(73, 78, 64) :
                        style == 2 ? Color.rgb(119, 77, 48) : Color.rgb(86, 64, 54);
                drawWallPanel(c, ax, ay, bx, by, 0.32f, 0.68f, 0f, 0.88f, wallHeight,
                        doorColor, Color.rgb(48, 34, 25));
                float doorX = (ax + bx) * 0.5f + (bx - ax) * 0.09f;
                float doorY = (ay + by) * 0.5f - wallHeight * 0.43f;
                paint.setColor(Color.rgb(225, 184, 104));
                c.drawCircle(doorX, doorY, Math.max(1.5f, density * 1.7f), paint);
                if (style == 2) {
                    paint.setColor(Color.rgb(115, 76, 48));
                    shape.reset();
                    shape.moveTo(ax + (bx - ax) * 0.24f, ay + (by - ay) * 0.24f - wallHeight * 0.91f);
                    shape.lineTo(ax + (bx - ax) * 0.76f, ay + (by - ay) * 0.76f - wallHeight * 0.91f);
                    shape.lineTo(ax + (bx - ax) * 0.84f, ay + (by - ay) * 0.84f - wallHeight * 0.79f);
                    shape.lineTo(ax + (bx - ax) * 0.16f, ay + (by - ay) * 0.16f - wallHeight * 0.79f);
                    shape.close();
                    c.drawPath(shape, paint);
                }
            } else {
                float span = style == 1 ? 0.24f : 0.21f;
                drawWallPanel(c, ax, ay, bx, by, 0.17f, 0.17f + span, 0.46f, 0.72f, wallHeight,
                        windowFill, windowBorder);
                drawWallPanel(c, ax, ay, bx, by, 0.63f, 0.63f + span, 0.46f, 0.72f, wallHeight,
                        windowFill, windowBorder);
            }
        }

        private void drawWallPanel(Canvas c, float ax, float ay, float bx, float by,
                                   float t0, float t1, float bottom, float top, float wallHeight,
                                   int fill, int border) {
            float x0 = ax + (bx - ax) * t0, x1 = ax + (bx - ax) * t1;
            float y0 = ay + (by - ay) * t0, y1 = ay + (by - ay) * t1;
            shape.reset();
            shape.moveTo(x0, y0 - wallHeight * bottom);
            shape.lineTo(x1, y1 - wallHeight * bottom);
            shape.lineTo(x1, y1 - wallHeight * top);
            shape.lineTo(x0, y0 - wallHeight * top);
            shape.close();
            paint.setStyle(Paint.Style.FILL);
            paint.setColor(fill);
            c.drawPath(shape, paint);
            paint.setStyle(Paint.Style.STROKE);
            paint.setStrokeWidth(Math.max(1f, density));
            paint.setColor(border);
            c.drawPath(shape, paint);
            paint.setStyle(Paint.Style.FILL);
            if (top - bottom > 0.2f) {
                paint.setColor(Color.argb(62, 218, 230, 208));
                c.drawLine(x0 + (x1 - x0) * 0.12f, y0 - wallHeight * (bottom + 0.06f),
                        x0 + (x1 - x0) * 0.88f, y0 + (y1 - y0) * 0.88f - wallHeight * (bottom + 0.06f), paint);
            }
        }

        private void drawBuildingRoof(Canvas c, int index) {
            Building b = BUILDINGS[index];
            float wallHeight = tileW * 1.55f * b.height;
            int roofForm = Math.floorMod(index, 4);
            float profile = roofForm == 0 ? 1.18f : roofForm == 1 ? 0.78f :
                    roofForm == 2 ? 1.02f : 0.58f;
            float ridgeRise = b.height * (b.style == 1 ? 0.70f : b.style == 2 ? 0.74f :
                    b.style == 3 ? 0.34f : 0.56f) * profile;
            float ridgeHeight = wallHeight + tileW * ridgeRise;
            // Different roof overhangs and ridge lengths give the village varied
            // silhouettes instead of repeating the same square gable on every lot.
            float roofWidth = b.width * 0.5f + (roofForm == 1 ? 0.28f : 0.16f);
            float roofDepth = b.depth * 0.5f + (roofForm == 3 ? 0.30f : 0.16f);
            float ridgeSpan = roofForm == 2 ? roofWidth * 0.58f : roofWidth;
            for (int i = 0; i < 4; i++) {
                float lx = (i == 1 || i == 2) ? roofWidth : -roofWidth;
                float lz = i >= 2 ? roofDepth : -roofDepth;
                float wx = b.x + lx * b.cosRotation - lz * b.sinRotation;
                float wz = b.z + lx * b.sinRotation + lz * b.cosRotation;
                roofPointX[i] = projectX(wx, wz);
                roofPointY[i] = projectY(wx, wz) - wallHeight;
            }
            float ridgeAx = b.x - b.cosRotation * ridgeSpan;
            float ridgeAz = b.z - b.sinRotation * ridgeSpan;
            float ridgeBx = b.x + b.cosRotation * ridgeSpan;
            float ridgeBz = b.z + b.sinRotation * ridgeSpan;
            float rax = projectX(ridgeAx, ridgeAz), ray = projectY(ridgeAx, ridgeAz) - ridgeHeight;
            float rbx = projectX(ridgeBx, ridgeBz), rby = projectY(ridgeBx, ridgeBz) - ridgeHeight;
            // Close both gable ends first; roof slopes are then drawn over their
            // seams so the wall fill cannot cover any visible part of the roof.
            float roofSlope = ridgeRise / Math.max(0.1f, roofDepth);
            float roofNormalLength = (float) Math.sqrt(1f + roofSlope * roofSlope);
            float roofHorizontalNormal = roofSlope / roofNormalLength;
            float roofUpNormal = 1f / roofNormalLength;
            float frontNx = b.sinRotation * roofHorizontalNormal;
            float frontNz = -b.cosRotation * roofHorizontalNormal;
            int gableLeft = sunLitColor(ROOF_GABLE_COLORS[b.style], -b.cosRotation, -b.sinRotation, 0.20f);
            int gableRight = sunLitColor(ROOF_GABLE_COLORS[b.style], b.cosRotation, b.sinRotation, 0.20f);
            drawRoofGable(c, roofPointX[0], roofPointY[0], roofPointX[3], roofPointY[3],
                    rax, ray, gableLeft);
            drawRoofGable(c, roofPointX[1], roofPointY[1], roofPointX[2], roofPointY[2],
                    rbx, rby, gableRight);
            drawRoofFace(c, roofPointX[0], roofPointY[0], roofPointX[1], roofPointY[1], rbx, rby, rax, ray,
                    sunLitColor(ROOF_FRONT_COLORS[b.style], frontNx, frontNz, roofUpNormal));
            drawRoofFace(c, rax, ray, rbx, rby, roofPointX[2], roofPointY[2], roofPointX[3], roofPointY[3],
                    sunLitColor(ROOF_BACK_COLORS[b.style], -frontNx, -frontNz, roofUpNormal));
            paint.setStyle(Paint.Style.STROKE);
            paint.setStrokeWidth(Math.max(1.2f, density * 1.4f));
            paint.setColor(Color.rgb(68, 43, 34));
            c.drawLine(rax, ray, rbx, rby, paint);
            paint.setStyle(Paint.Style.FILL);

            // A small chimney gives one of the house variants a different silhouette.
            if (b.style == 1) {
                float chimneyWorldX = b.x - (float) Math.cos(b.rotation) * b.width * 0.22f;
                float chimneyWorldZ = b.z - (float) Math.sin(b.rotation) * b.width * 0.22f;
                float chimneyX = projectX(chimneyWorldX, chimneyWorldZ);
                float chimneyY = projectY(chimneyWorldX, chimneyWorldZ) -
                        wallHeight - tileW * ridgeRise * 0.58f;
                rounded.set(chimneyX - tileW * 0.09f, chimneyY - tileW * 0.48f,
                        chimneyX + tileW * 0.09f, chimneyY + tileW * 0.05f);
                paint.setColor(Color.rgb(105, 63, 49));
                c.drawRect(rounded, paint);
                paint.setColor(Color.rgb(65, 47, 40));
                c.drawRect(chimneyX - tileW * 0.12f, chimneyY - tileW * 0.50f,
                        chimneyX + tileW * 0.12f, chimneyY - tileW * 0.41f, paint);
            }
        }

        private void drawRoofGable(Canvas c, float x1, float y1, float x2, float y2,
                                   float ridgeX, float ridgeY, int color) {
            shape.reset();
            shape.moveTo(x1, y1);
            shape.lineTo(ridgeX, ridgeY);
            shape.lineTo(x2, y2);
            shape.close();
            paint.setStyle(Paint.Style.FILL);
            paint.setColor(color);
            c.drawPath(shape, paint);
            paint.setStyle(Paint.Style.FILL);
        }

        private void drawRoofFace(Canvas c, float x1, float y1, float x2, float y2,
                                  float x3, float y3, float x4, float y4, int color) {
            shape.reset();
            shape.moveTo(x1, y1); shape.lineTo(x2, y2);
            shape.lineTo(x3, y3); shape.lineTo(x4, y4); shape.close();
            paint.setStyle(Paint.Style.FILL);
            paint.setColor(color);
            c.drawPath(shape, paint);
            paint.setStyle(Paint.Style.STROKE);
            paint.setStrokeWidth(Math.max(1f, density));
            paint.setColor(Color.rgb(69, 43, 34));
            c.drawPath(shape, paint);
            // Subtle shingle courses and seams make the roof read as a surface,
            // not as a single flat polygon. Lines stay inside the roof quad.
            paint.setStrokeWidth(Math.max(0.65f, density * 0.75f));
            paint.setColor(Color.argb(48, 37, 26, 20));
            for (int row = 1; row <= 5; row++) {
                float t = row / 6f;
                float sx = x1 + (x4 - x1) * t;
                float sy = y1 + (y4 - y1) * t;
                float ex = x2 + (x3 - x2) * t;
                float ey = y2 + (y3 - y2) * t;
                c.drawLine(sx, sy, ex, ey, paint);
            }
            for (int col = 1; col <= 8; col++) {
                float t = col / 9f;
                float sx = x1 + (x2 - x1) * t;
                float sy = y1 + (y2 - y1) * t;
                float ex = x4 + (x3 - x4) * t;
                float ey = y4 + (y3 - y4) * t;
                c.drawLine(sx, sy, ex, ey, paint);
            }
            paint.setStyle(Paint.Style.FILL);
        }

        private float cross(float ax, float ay, float bx, float by, float cx, float cy) {
            return (bx - ax) * (cy - ay) - (by - ay) * (cx - ax);
        }

        private void drawBuildingShadows(Canvas c) {
            float solarPhase = (gameTimeHours - 6f) * ((float) Math.PI / 12f);
            float elevation = Math.max(0.12f, (float) Math.sin(solarPhase));
            float horizontal = (float) Math.sqrt(Math.max(0f, 1f - elevation * elevation));
            float sunLength = Math.max(0.001f, (float) Math.hypot(sunScreenDx, sunScreenDy));
            float sunX = sunScreenDx / sunLength;
            float sunZ = sunScreenDy / sunLength;
            float daylight = daylightFactor;
            int fillAlpha = Math.round(5f + 38f * daylight);

            for (Building b : BUILDINGS) {
                if (!buildingVisible(b)) continue;

                // The shadow is the convex hull of the building footprint and the
                // same footprint translated opposite the world-space sun vector.
                // A hull, rather than joining matching corners, prevents bow-ties
                // and self-intersections when sun direction changes.
                float shadowLength = Math.max(0.06f,
                        Math.min(8.5f, b.height * 0.92f * horizontal / elevation));
                float shiftX = -sunX * shadowLength;
                float shiftZ = -sunZ * shadowLength;
                for (int i = 0; i < 4; i++) {
                    float wx = buildingCornerX(b, i);
                    float wz = buildingCornerZ(b, i);
                    shadowPointX[i] = projectX(wx, wz);
                    shadowPointY[i] = projectY(wx, wz);
                    shadowPointX[i + 4] = projectX(wx + shiftX, wz + shiftZ);
                    shadowPointY[i + 4] = projectY(wx + shiftX, wz + shiftZ);
                }

                // Insertion-sort the eight screen-space points by x, then y.
                for (int i = 1; i < 8; i++) {
                    float x = shadowPointX[i], y = shadowPointY[i];
                    int j = i - 1;
                    while (j >= 0 && (shadowPointX[j] > x ||
                            (shadowPointX[j] == x && shadowPointY[j] > y))) {
                        shadowPointX[j + 1] = shadowPointX[j];
                        shadowPointY[j + 1] = shadowPointY[j];
                        j--;
                    }
                    shadowPointX[j + 1] = x;
                    shadowPointY[j + 1] = y;
                }

                int count = 0;
                for (int i = 0; i < 8; i++) {
                    while (count >= 2 && cross(shadowHullX[count - 2], shadowHullY[count - 2],
                            shadowHullX[count - 1], shadowHullY[count - 1],
                            shadowPointX[i], shadowPointY[i]) <= 0f) count--;
                    shadowHullX[count] = shadowPointX[i];
                    shadowHullY[count] = shadowPointY[i];
                    count++;
                }
                int lowerCount = count;
                for (int i = 6; i >= 0; i--) {
                    while (count > lowerCount && cross(shadowHullX[count - 2], shadowHullY[count - 2],
                            shadowHullX[count - 1], shadowHullY[count - 1],
                            shadowPointX[i], shadowPointY[i]) <= 0f) count--;
                    shadowHullX[count] = shadowPointX[i];
                    shadowHullY[count] = shadowPointY[i];
                    count++;
                }
                if (count > 1) count--;

                if (count >= 3) {
                    shape.reset();
                    shape.moveTo(shadowHullX[0], shadowHullY[0]);
                    for (int i = 1; i < count; i++) shape.lineTo(shadowHullX[i], shadowHullY[i]);
                    shape.close();

                    float centerScreenX = projectX(b.x, b.z);
                    float centerScreenY = projectY(b.x, b.z);
                    float endScreenX = projectX(b.x + shiftX, b.z + shiftZ);
                    float endScreenY = projectY(b.x + shiftX, b.z + shiftZ);
                    float gradientDx = endScreenX - centerScreenX;
                    float gradientDy = endScreenY - centerScreenY;
                    float gradientLength = Math.max(0.001f, (float) Math.hypot(gradientDx, gradientDy));
                    float perpendicularX = -gradientDy / gradientLength;
                    float perpendicularY = gradientDx / gradientLength;
                    shadowGradientValues[0] = perpendicularX;
                    shadowGradientValues[1] = gradientDx;
                    shadowGradientValues[2] = centerScreenX;
                    shadowGradientValues[3] = perpendicularY;
                    shadowGradientValues[4] = gradientDy;
                    shadowGradientValues[5] = centerScreenY;
                    shadowGradientValues[6] = 0f;
                    shadowGradientValues[7] = 0f;
                    shadowGradientValues[8] = 1f;
                    shadowGradientMatrix.setValues(shadowGradientValues);
                    shadowGradientShader.setLocalMatrix(shadowGradientMatrix);

                    shadowPaint.setShader(null);
                    shadowPaint.setStyle(Paint.Style.STROKE);
                    shadowPaint.setStrokeJoin(Paint.Join.ROUND);
                    shadowPaint.setStrokeCap(Paint.Cap.ROUND);
                    shadowPaint.setStrokeWidth(tileW * 0.15f);
                    shadowPaint.setColor(Color.argb(Math.max(2, fillAlpha / 5), 12, 17, 12));
                    c.drawPath(shape, shadowPaint);
                    shadowPaint.setShader(shadowGradientShader);
                    shadowPaint.setStyle(Paint.Style.FILL);
                    shadowPaint.setColor(Color.WHITE);
                    c.drawPath(shape, shadowPaint);
                    shadowPaint.setShader(null);
                }

                // Keep a compact, soft contact component directly under the walls.
                float cx = projectX(b.x, b.z);
                float cy = projectY(b.x, b.z) + tileH * 0.10f;
                drawSoftShadow(c, cx, cy, tileW * (b.width + b.depth) * 0.14f,
                        tileH * (b.width + b.depth) * 0.12f, 76);
            }
        }

        private void drawSoftShadow(Canvas c, float x, float y, float radiusX, float radiusY, int alpha) {
            // Contact shadows stay flat on the ground directly beneath each object.
            // Avoid camera-relative offsets and rotations that made them appear to slide.
            c.save();
            c.translate(x, y);
            c.scale(Math.max(1f, radiusX), Math.max(1f, radiusY));
            shadowPaint.setShader(softShadowShader);
            shadowPaint.setAlpha(Math.round(alpha * (0.28f + 0.72f * daylightFactor)));
            shadowPaint.setStyle(Paint.Style.FILL);
            c.drawCircle(0f, 0f, 1f, shadowPaint);
            c.restore();
            shadowPaint.setShader(null);
        }

        private Bitmap createTreeSprite(int seed) {
            float unit = 56f * density;
            int width = Math.max(8, Math.round(unit * 1.05f));
            int height = Math.max(8, Math.round(unit * 1.62f));
            Bitmap bitmap = Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888);
            Canvas c = new Canvas(bitmap);
            drawTreeArtwork(c, width * 0.5f, height - unit * 0.02f, seed);
            return bitmap;
        }

        private void drawTree(Canvas c, float x, float base, int seed) {
            float unit = tileW;
            float sunAngle = (gameTimeHours - 6f) * ((float) Math.PI / 12f);
            float elevation = Math.max(0.14f, (float) Math.sin(sunAngle));
            float horizontal = (float) Math.sqrt(Math.max(0f, 1f - elevation * elevation));
            float shadowLength = Math.min(2.8f, 1.35f * horizontal / elevation);
            float shadowX = -(sunScreenDx * projXX + sunScreenDy * projXZ) * shadowLength;
            float shadowY = -(sunScreenDx * projYX + sunScreenDy * projYZ) * shadowLength;
            drawSoftShadow(c, x + shadowX, base + shadowY + unit * 0.02f,
                    unit * (0.42f + shadowLength * 0.08f), unit * 0.17f, 210);

            Bitmap sprite = treeSpriteCache[seed & 7];
            if (sprite != null) {
                rounded.set(x - unit * 0.525f, base - unit * 1.62f,
                        x + unit * 0.525f, base);
                c.drawBitmap(sprite, null, rounded, treeBitmapPaint);
            }
        }

        private void drawTreeArtwork(Canvas c, float x, float base, int seed) {
            float unit = 56f * density;
            paint.setColor((seed & 1) == 0 ? Color.rgb(102, 75, 47) : Color.rgb(115, 81, 48));
            rounded.set(x - unit * 0.075f, base - unit * 0.56f,
                    x + unit * 0.075f, base);
            c.drawRoundRect(rounded, unit * 0.035f, unit * 0.035f, paint);

            int deep = (seed & 2) == 0 ? Color.rgb(42, 91, 50) : Color.rgb(47, 99, 53);
            int mid = (seed & 4) == 0 ? Color.rgb(59, 117, 58) : Color.rgb(65, 125, 62);
            int light = Color.rgb(86, 143, 69);
            float crown = unit * 1.48f;
            triangle(c, x, base - crown, x - unit * 0.43f, base - unit * 0.31f,
                    x + unit * 0.40f, base - unit * 0.31f, deep);
            triangle(c, x, base - crown * 0.73f, x - unit * 0.38f, base - unit * 0.12f,
                    x + unit * 0.38f, base - unit * 0.12f, mid);
            triangle(c, x, base - crown * 0.46f, x - unit * 0.31f, base + unit * 0.06f,
                    x + unit * 0.32f, base + unit * 0.06f, light);
            paint.setColor(Color.argb(78, 202, 222, 139));
            paint.setStrokeWidth(Math.max(1f, density * 1.3f));
            c.drawLine(x - unit * 0.10f, base - crown * 0.88f,
                    x - unit * 0.24f, base - crown * 0.50f, paint);
        }

        private void triangle(Canvas c, float tx, float ty, float ax, float ay, float bx, float by, int color) {
            shape.reset();
            shape.moveTo(tx, ty);
            shape.lineTo(ax, ay);
            shape.lineTo(bx, by);
            shape.close();
            paint.setColor(color);
            paint.setStyle(Paint.Style.FILL);
            c.drawPath(shape, paint);
        }

        private void drawRock(Canvas c, float x, float base, int seed) {
            float r = tileW * (0.16f + Math.floorMod(seed, 6) * 0.012f);
            float shadowX = -(sunScreenDx * projXX + sunScreenDy * projXZ) * 0.32f;
            float shadowY = -(sunScreenDx * projYX + sunScreenDy * projYZ) * 0.32f;
            drawSoftShadow(c, x + shadowX, base + shadowY + r * 0.08f,
                    r * 1.30f, r * 0.46f, 205);
            shape.reset();
            shape.moveTo(x - r, base);
            shape.lineTo(x - r * 0.62f, base - r * 0.68f);
            shape.lineTo(x + r * 0.18f, base - r);
            shape.lineTo(x + r, base - r * 0.28f);
            shape.lineTo(x + r * 0.74f, base + r * 0.12f);
            shape.close();
            paint.setColor((seed & 1) == 0 ? Color.rgb(117, 126, 103) : Color.rgb(132, 136, 111));
            c.drawPath(shape, paint);
            paint.setColor(Color.argb(115, 209, 211, 172));
            paint.setStrokeWidth(Math.max(1f, density));
            c.drawLine(x - r * 0.55f, base - r * 0.56f, x + r * 0.14f, base - r * 0.82f, paint);
        }

        private void drawGroundDetail(Canvas c, float x, float y, int seed, boolean pathTile) {
            float d = density;
            if (pathTile) {
                paint.setStyle(Paint.Style.STROKE);
                paint.setStrokeWidth(Math.max(0.7f, d * 0.8f));
                paint.setColor(Color.argb(44, 78, 57, 37));
                float shift = (Math.floorMod(seed, 5) - 2) * d * 2f;
                c.drawLine(x - d * 8f, y + shift, x + d * 5f, y + shift - d, paint);
                c.drawLine(x + d * 2f, y + d * 4f, x + d * 10f, y + d * 3f, paint);
            } else {
                paint.setStyle(Paint.Style.STROKE);
                paint.setStrokeCap(Paint.Cap.ROUND);
                paint.setStrokeWidth(Math.max(0.8f, d));
                paint.setColor(Color.argb(75, 43, 78, 40));
                float spread = (Math.floorMod(seed, 4) + 3f) * d;
                c.drawLine(x - spread, y + d * 3f, x - spread - d * 2f, y - d * 3f, paint);
                c.drawLine(x, y + d * 3f, x + d, y - d * 4f, paint);
                c.drawLine(x + spread, y + d * 3f, x + spread + d * 2f, y - d * 2f, paint);
            }
            paint.setStyle(Paint.Style.FILL);
        }

        private void drawFlower(Canvas c, float x, float y, int seed) {
            float d = density;
            paint.setColor(Color.argb(135, 40, 82, 43));
            c.drawLine(x, y + d * 3, x, y - d * 3, paint);
            int color = Math.floorMod(seed, 3) == 0 ? Color.rgb(239, 206, 124) :
                    (Math.floorMod(seed, 3) == 1 ? Color.rgb(232, 224, 190) : Color.rgb(206, 167, 192));
            paint.setColor(color);
            c.drawCircle(x, y - d * 3.5f, d * 2.2f, paint);
        }

        private void drawPlayer(Canvas c) {
            drawPlayer(c, true);
        }

        private void drawPlayer(Canvas c, boolean drawShadow) {
            float base = playerScreenY + tileH * 0.05f;
            boolean moving = (walkHeld || runHeld) && !(faceTurnActive && faceTurnChangesDirection);
            hasFlashlightHandPoint = false;
            if (drawShadow) {
                drawSoftShadow(c, playerScreenX, base + tileH * 0.02f, tileW * 0.36f, tileH * 0.20f, 220);
            }

            if (faceTurnActive && turnSheet != null && turnFrames != null) {
                int frame = Math.max(0, Math.min(11, Math.round(faceTurnFramePosition())));
                drawNormalizedFrame(c, turnSheet, turnFrames[frame], turnRefHeight, false, frame >= 6);
                return;
            }
            if (turnAroundActive && turnAroundSheet != null && turnAroundFrames != null) {
                int frame = Math.max(0, Math.min(turnAroundFrames.length - 1, Math.round(turnAroundFrame)));
                drawNormalizedFrame(c, turnAroundSheet, turnAroundFrames[frame], turnAroundRefHeight,
                        false, turnAroundFrontView);
                return;
            }
            if (sideTurnActive) {
                if (sideTurnUsesMovementSheet) {
                    Bitmap turnImage;
                    SpriteFrame[] frames;
                    float refHeight;
                    if (sideTurnUsesFrontSheet) {
                        turnImage = sideTurnUsesRunSheet ? runTurnFrontSheet : walkTurnFrontSheet;
                        frames = sideTurnUsesRunSheet ? runTurnFrontFrames : walkTurnFrontFrames;
                        refHeight = sideTurnUsesRunSheet ? runTurnFrontRefHeight : walkTurnFrontRefHeight;
                    } else {
                        turnImage = sideTurnUsesRunSheet ? runTurnSheet : walkTurnSheet;
                        frames = sideTurnUsesRunSheet ? runTurnFrames : walkTurnFrames;
                        refHeight = sideTurnUsesRunSheet ? runTurnRefHeight : walkTurnRefHeight;
                    }
                    int frame = Math.max(0, Math.min(SIDE_TURN_LAST_FRAME, sideTurnFrame));
                    drawNormalizedFrame(c, turnImage, frames[frame], refHeight,
                            sideTurnDirection < 0, sideTurnUsesFrontSheet);
                    return;
                }
                if (turnSheet != null && turnFrames != null) {
                    float t = Math.min(1f, sideTurnElapsed / sideTurnDuration);
                    float cyclePosition = Math.min(sideTurnCycles - 0.0001f, t * sideTurnCycles);
                    float cycleProgress = cyclePosition - (float) Math.floor(cyclePosition);
                    float phase = cycleProgress < 0.5f ? cycleProgress * 2f : (1f - cycleProgress) * 2f;
                    float framePosition = sideTurnStartFrame +
                            (sideTurnMiddleFrame - sideTurnStartFrame) * phase;
                    int frame = Math.max(0, Math.min(11, Math.round(framePosition)));
                    drawNormalizedFrame(c, turnSheet, turnFrames[frame], turnRefHeight,
                            sideTurnDirection < 0, sideTurnUsesFrontSheet);
                    return;
                }
            }
            if (spriteSheet == null) {
                drawFallbackPlayer(c, playerScreenX, base);
                return;
            }

            boolean visibleFront = cameraFront;
            if (!moving && !faceTurnActive && turnSheet != null && turnFrames != null) {
                drawNormalizedFrame(c, turnSheet, turnFrames[visibleFront ? 11 : 0],
                        turnRefHeight, false, visibleFront);
                return;
            }

            boolean running = runHeld;
            Bitmap walkSheet = running ? (visibleFront ? runTowardSheet : runAwaySheet) :
                    (visibleFront ? frontWalkSheet : backWalkSheet);
            SpriteFrame[] walkFrames = running ? (visibleFront ? runTowardFrames : runAwayFrames) :
                    (visibleFront ? frontWalkFrames : backWalkFrames);
            float walkHeight = running ? (visibleFront ? runTowardRefHeight : runAwayRefHeight) :
                    (visibleFront ? frontWalkRefHeight : backWalkRefHeight);
            if (moving && walkSheet != null && walkFrames != null) {
                // Both sprite sheets are authored in ordinary row-major order. The old
                // alternating-row remap skipped poses and ended the loop mid-step.
                int frame = animationFrame;
                drawNormalizedFrame(c, walkSheet, walkFrames[frame], walkHeight, false, visibleFront);
                return;
            }

            float relative = headingStep + (facingBackward ? 4f : 0f) - cameraStep;
            float facing = relative;
            int column = Math.floorMod(Math.round(facing), 8);
            int row = moving ? (animationFrame / 6) : 0;
            int index = row * 8 + column;
            if (directionFrames != null && index < directionFrames.length) {
                drawNormalizedFrame(c, spriteSheet, directionFrames[index], directionRefHeight, false, visibleFront);
            }
        }
        private void drawNormalizedFrame(Canvas c, Bitmap sheet, SpriteFrame frame, float referenceHeight,
                                         boolean mirror, boolean frontView) {
            if (sheet == null || frame == null) return;
            float scale = tileW * 1.58f / Math.max(1f, referenceHeight);
            float frameWidth = (frame.right - frame.left) * scale;
            float frameHeight = (frame.bottom - frame.top) * scale;
            float anchorOffset = (frame.anchorX - frame.left) * scale;
            float left = playerScreenX - anchorOffset;
            float top = playerScreenY + tileH * 0.05f - frameHeight;
            rounded.set(left, top, left + frameWidth, top + frameHeight);
            spriteSource.set(frame.left, frame.top, frame.right, frame.bottom);
            spritePaint.setAlpha(255);
            spritePaint.setFilterBitmap(true);
            float handX = frontView ? frame.leftHandX : frame.rightHandX;
            float handY = frontView ? frame.leftHandY : frame.rightHandY;
            flashlightHandX = left + (handX - frame.left) * scale;
            flashlightHandY = top + (handY - frame.top) * scale;
            if (mirror) flashlightHandX = 2f * playerScreenX - flashlightHandX;
            hasFlashlightHandPoint = true;
            if (mirror) {
                c.save();
                c.scale(-1f, 1f, playerScreenX, playerScreenY + tileH * 0.05f);
                c.drawBitmap(sheet, spriteSource, rounded, spritePaint);
                c.restore();
            } else {
                c.drawBitmap(sheet, spriteSource, rounded, spritePaint);
            }
        }

        private void drawFallbackPlayer(Canvas c, float x, float base) {
            float d = density;
            paint.setColor(Color.rgb(52, 58, 54));
            rounded.set(x - 10 * d, base - 45 * d, x + 10 * d, base - 12 * d);
            c.drawRoundRect(rounded, 5 * d, 5 * d, paint);
            paint.setColor(Color.rgb(85, 83, 56));
            c.drawRect(x - 8 * d, base - 13 * d, x + 8 * d, base + 2 * d, paint);
            paint.setColor(Color.rgb(201, 161, 125));
            c.drawCircle(x, base - 51 * d, 9 * d, paint);
            boolean frontView = cameraFront;
            flashlightHandX = x + (frontView ? -8f : 8f) * d;
            flashlightHandY = base - 23f * d;
            hasFlashlightHandPoint = true;
        }

        private void drawCompass(Canvas c, float cx, float cy, float radius, int facingHeading) {
            float d = density;
            paint.setStyle(Paint.Style.FILL);
            paint.setColor(Color.argb(175, 18, 35, 29));
            c.drawCircle(cx, cy, radius, paint);
            paint.setStyle(Paint.Style.STROKE);
            paint.setStrokeWidth(1.5f * d);
            paint.setColor(Color.argb(210, 210, 224, 196));
            c.drawCircle(cx, cy, radius, paint);

            c.save();
            c.rotate((facingHeading - 1) * 45f, cx, cy);
            paint.setStyle(Paint.Style.FILL);
            paint.setColor(MINT);
            shape.reset();
            shape.moveTo(cx, cy - radius * 0.68f);
            shape.lineTo(cx - radius * 0.20f, cy + radius * 0.18f);
            shape.lineTo(cx, cy + radius * 0.04f);
            shape.lineTo(cx + radius * 0.20f, cy + radius * 0.18f);
            shape.close();
            c.drawPath(shape, paint);
            paint.setColor(Color.argb(190, 243, 237, 213));
            shape.reset();
            shape.moveTo(cx, cy + radius * 0.68f);
            shape.lineTo(cx - radius * 0.16f, cy - radius * 0.08f);
            shape.lineTo(cx + radius * 0.16f, cy - radius * 0.08f);
            shape.close();
            c.drawPath(shape, paint);
            c.restore();

            paint.setStyle(Paint.Style.FILL);
            paint.setColor(CREAM);
            c.drawCircle(cx, cy, 2.2f * d, paint);
        }

        private void drawHud(Canvas c) {
            float d = density;
            panel(c, 18 * d, 16 * d, 221 * d, 75 * d, Color.argb(214, 23, 43, 34), 14 * d);
            drawText(c, "ИЗОРПИЯ  •  RPG", 32 * d, 40 * d, 15 * d, CREAM, true, Paint.Align.LEFT);
            drawText(c, "СЕВЕРНАЯ ТРОПА", 32 * d, 62 * d, 10 * d, MINT, true, Paint.Align.LEFT);

            float panelW = Math.min(230 * d, w * 0.38f);
            panel(c, w - panelW - 18 * d, 16 * d, w - 18 * d, 75 * d,
                    Color.argb(214, 23, 43, 34), 14 * d);
            drawText(c, "НАПРАВЛЕНИЕ", w - panelW + 2 * d, 40 * d, 9 * d,
                    Color.rgb(192, 212, 180), true, Paint.Align.LEFT);
            int facingHeading = Math.floorMod(heading + (facingBackward ? 4 : 0), 8);
            drawText(c, SHORT_DIRECTIONS[facingHeading] + "  •  " +
                            (Math.floorMod(facingHeading - 1, 8) * 45) + "°",
                    w - panelW + 2 * d, 62 * d, 13 * d, CREAM, true, Paint.Align.LEFT);
            drawFlashlightButton(c, w - 50 * d, 105 * d, 20 * d);
            drawCompass(c, 34f * d, h * 0.48f, 23f * d, facingHeading);
            int hour = (int) gameTimeHours;
            int minute = (int) ((gameTimeHours - hour) * 60f);
            int minuteOfDay = hour * 60 + minute;
            if (minuteOfDay != cachedClockMinute) {
                cachedClockMinute = minuteOfDay;
                cachedClockText = String.format(java.util.Locale.ROOT, "%02d:%02d", hour, minute);
            }
            String clock = cachedClockText;
            panel(c, 18f * d, 88f * d, 102f * d, 126f * d,
                    Color.argb(205, 23, 43, 34), 10f * d);
            drawText(c, clock, 60f * d, 113f * d, 16f * d, CREAM, true, Paint.Align.CENTER);

            if (messageTime > 0f) {
                float alpha = Math.min(1f, messageTime * 2.5f);
                int fill = Color.argb((int) (210 * alpha), 23, 43, 34);
                float cx = w * 0.5f, cy = 34 * d;
                panel(c, cx - 165 * d, cy - 18 * d, cx + 165 * d, cy + 18 * d, fill, 18 * d);
                drawText(c, message, cx, cy + 5 * d, 11 * d, MINT, true, Paint.Align.CENTER);
            }
        }

        private float controlsRadius() {
            return Math.min(42f * density, h * 0.15f);
        }

        private float controlsRowY() {
            return h - controlsRadius() - 18f * density;
        }

        private float turnAroundRadius() {
            return Math.min(34f * density, controlsRadius() * 0.82f);
        }

        private float turnAroundY() {
            return controlsRowY() - controlsRadius() - turnAroundRadius() - 14f * density;
        }

        private void drawTurnAroundButton(Canvas c, float x, float y, float r) {
            float d = density;
            buttonBase(c, x, y, r, false);
            paint.setColor(CREAM);
            paint.setStyle(Paint.Style.STROKE);
            paint.setStrokeWidth(2.6f * d);
            rounded.set(x - 11f * d, y - 11f * d, x + 11f * d, y + 11f * d);
            c.drawArc(rounded, 35f, 285f, false, paint);
            paint.setStyle(Paint.Style.FILL);
            shape.reset();
            shape.moveTo(x + 10f * d, y - 6f * d);
            shape.lineTo(x + 3f * d, y - 7f * d);
            shape.lineTo(x + 8f * d, y + 1f * d);
            shape.close();
            c.drawPath(shape, paint);
            drawText(c, "180°", x, y + 22f * d, 8f * d, CREAM, true, Paint.Align.CENTER);
        }

        private void drawFlashlightButton(Canvas c, float x, float y, float r) {
            float d = density;
            buttonBase(c, x, y, r, flashlightOn);
            int fg = flashlightOn ? DARK : CREAM;
            paint.setColor(fg);
            paint.setStrokeWidth(1.8f * d);
            c.drawCircle(x, y - 5f * d, 3.2f * d, paint);
            c.drawLine(x, y - 12f * d, x, y - 9f * d, paint);
            c.drawLine(x - 7f * d, y - 9f * d, x - 5f * d, y - 7f * d, paint);
            c.drawLine(x + 7f * d, y - 9f * d, x + 5f * d, y - 7f * d, paint);
            drawText(c, "СВЕТ", x, y + 13f * d, 7f * d, fg, true, Paint.Align.CENTER);
        }
        private void drawControls(Canvas c) {
            float d = density;
            float r = controlsRadius();
            float y = controlsRowY();
            float leftX = 58 * d, rightX = 151 * d;
            float backX = w - 244 * d, walkX = w - 151 * d, runX = w - 58 * d;

            paint.setColor(Color.argb(30, 20, 38, 28));
            c.drawRect(0, h - 126 * d, w, h, paint);

            drawTurnButton(c, leftX, y, r, true);
            drawTurnButton(c, rightX, y, r, false);
            drawActionButton(c, backX, y, r, "НАЗАД", facingBackward);
            drawActionButton(c, walkX, y, r, "ШАГ", walkHeld);
            drawActionButton(c, runX, y, r, "БЕГ", runHeld);
            drawTurnAroundButton(c, runX, turnAroundY(), turnAroundRadius());

            drawText(c, "ШАГ/БЕГ — УДЕРЖИВАТЬ  •  НАЗАД — ПОВОРОТ 180°", w * 0.5f, h - 21 * d, 8 * d,
                    Color.argb(205, 243, 237, 213), true, Paint.Align.CENTER);
        }
        private void drawTurnButton(Canvas c, float x, float y, float r, boolean left) {
            float d = density;
            buttonBase(c, x, y, r, false);
            float dir = left ? -1f : 1f;
            paint.setColor(CREAM);
            paint.setStyle(Paint.Style.STROKE);
            paint.setStrokeWidth(3.2f * d);
            c.drawLine(x - dir * 12 * d, y - 2 * d, x + dir * 3 * d, y - 2 * d, paint);
            paint.setStyle(Paint.Style.FILL);
            shape.reset();
            shape.moveTo(x + dir * 12 * d, y - 2 * d);
            shape.lineTo(x + dir * 2 * d, y - 11 * d);
            shape.lineTo(x + dir * 2 * d, y + 7 * d);
            shape.close();
            c.drawPath(shape, paint);
            drawText(c, "45°", x, y + r + 13 * d, 8 * d, CREAM, true, Paint.Align.CENTER);
        }
        private void drawActionButton(Canvas c, float x, float y, float r, String label, boolean active) {
            float d = density;
            buttonBase(c, x, y, r, active);
            int fg = active ? DARK : CREAM;
            if ("ШАГ".equals(label)) {
                paint.setColor(fg);
                paint.setStrokeWidth(2.3f * d);
                c.drawLine(x - 7 * d, y - 9 * d, x - 3 * d, y - 3 * d, paint);
                c.drawLine(x + 4 * d, y - 12 * d, x + 8 * d, y - 6 * d, paint);
            } else if ("НАЗАД".equals(label)) {
                paint.setColor(fg);
                paint.setStrokeWidth(2.3f * d);
                c.drawLine(x, y - 12 * d, x, y - 3 * d, paint);
                shape.reset();
                shape.moveTo(x - 7 * d, y - 6 * d);
                shape.lineTo(x, y + 1 * d);
                shape.lineTo(x + 7 * d, y - 6 * d);
                shape.close();
                c.drawPath(shape, paint);
            } else {
                paint.setColor(fg);
                paint.setStrokeWidth(2.3f * d);
                c.drawLine(x - 8 * d, y - 10 * d, x + 7 * d, y - 10 * d, paint);
                c.drawLine(x - 11 * d, y - 5 * d, x + 5 * d, y - 5 * d, paint);
            }
            drawText(c, label, x, y + 15 * d, "НАЗАД".equals(label) ? 10 * d : 13 * d,
                    fg, true, Paint.Align.CENTER);
        }
        private void buttonBase(Canvas c, float x, float y, float r, boolean active) {
            float d = density;
            paint.setStyle(Paint.Style.FILL);
            paint.setColor(Color.argb(74, 11, 25, 18));
            c.drawCircle(x, y + 3 * d, r + 2 * d, paint);
            paint.setColor(active ? MINT : Color.argb(224, 34, 57, 40));
            c.drawCircle(x, y, r, paint);
            paint.setStyle(Paint.Style.STROKE);
            paint.setStrokeWidth(1.4f * d);
            paint.setColor(active ? Color.rgb(218, 248, 183) : Color.argb(160, 227, 235, 207));
            c.drawCircle(x, y, r, paint);
            paint.setStyle(Paint.Style.FILL);
        }

        private void panel(Canvas c, float l, float t, float r, float b, int color, float radius) {
            rounded.set(l, t, r, b);
            paint.setStyle(Paint.Style.FILL);
            paint.setColor(color);
            c.drawRoundRect(rounded, radius, radius, paint);
        }

        private void drawText(Canvas c, String value, float x, float y, float size, int color,
                              boolean bold, Paint.Align align) {
            text.setTypeface(bold ? uiBold : uiRegular);
            text.setTextSize(size);
            text.setColor(color);
            text.setTextAlign(align);
            text.setStyle(Paint.Style.FILL);
            // Avoid a per-label hardware blur pass on every frame.
            c.drawText(value, x, y, text);
        }

        private float projectX(float x, float z) {
            return centerX + (x - cameraWorldX) * projXX + (z - cameraWorldZ) * projXZ + cameraSwayX;
        }

        private float projectY(float x, float z) {
            return centerY + (x - cameraWorldX) * projYX + (z - cameraWorldZ) * projYZ + cameraSwayY;
        }

        private boolean isPath(int x, int z) {
            // Main east-west street, a north-south lane, and two short residential
            // connectors form a legible village street plan around the central square.
            boolean mainStreet = Math.abs(z) <= 1;
            boolean northSouthLane = Math.abs(x) <= 1;
            boolean northResidentialLane = Math.abs(z + 13) <= 1 && Math.abs(x) <= 13;
            boolean southResidentialLane = Math.abs(z - 13) <= 1 && Math.abs(x) <= 13;
            return mainStreet || northSouthLane || northResidentialLane || southResidentialLane;
        }

        private boolean isSidewalk(int x,int z) {
            return (Math.abs(z)==2 && Math.abs(x)<=40) ||
                    (Math.abs(x)==2 && Math.abs(z)<=40);
        }

        private boolean insideBuilding(float x, float z) {
            for (Building b : BUILDINGS) {
                float dx = x - b.x, dz = z - b.z;
                float localX = dx * b.cosRotation + dz * b.sinRotation;
                float localZ = -dx * b.sinRotation + dz * b.cosRotation;
                if (Math.abs(localX) < b.width * 0.5f + 0.42f &&
                        Math.abs(localZ) < b.depth * 0.5f + 0.42f) return true;
            }
            return false;
        }

        private int cachedObjectKind(int x, int z) {
            int key = ((x & 0xffff) << 16) | (z & 0xffff);
            int cached = worldObjectCache.get(key, -1);
            if (cached >= 0) return cached;

            int kind = 0;
            if (!isPath(x, z) && !isSidewalk(x, z) && !insideBuilding(x, z)) {
                if (Math.floorMod(hash(x * 7 + 41, z * 5 - 23), 13) == 0) {
                    kind = 1;
                } else if (Math.floorMod(hash(x * 11 - 17, z * 3 + 53), 23) == 4) {
                    kind = 2;
                }
            }
            worldObjectCache.put(key, kind);
            return kind;
        }

        private boolean hasTree(int x, int z) {
            return cachedObjectKind(x, z) == 1;
        }

        private boolean hasRock(int x, int z) {
            return cachedObjectKind(x, z) == 2;
        }

        /**
         * Swept movement against oriented building footprints. Resolve each axis
         * independently so the player slides along walls instead of sticking.
         */
        private void moveWithCollision(float dx, float dz) {
            float length = Math.max(Math.abs(dx), Math.abs(dz));
            int steps = Math.max(1, (int) Math.ceil(length / 0.075f));
            float sx = dx / steps;
            float sz = dz / steps;
            for (int i = 0; i < steps; i++) {
                if (!blocked(px + sx, pz)) px += sx;
                if (!blocked(px, pz + sz)) pz += sz;
            }
        }

        private boolean blocked(float x, float z) {
            final float playerRadius = 0.24f;
            for (Building b : BUILDINGS) {
                float dx = x - b.x, dz = z - b.z;
                float localX = dx * b.cosRotation + dz * b.sinRotation;
                float localZ = -dx * b.sinRotation + dz * b.cosRotation;
                float halfX = b.width * 0.5f + playerRadius;
                float halfZ = b.depth * 0.5f + playerRadius;
                if (Math.abs(localX) <= halfX && Math.abs(localZ) <= halfZ) return true;
            }

            // Keep existing tree avoidance and add the actual lamp-post bases.
            int cx = Math.round(x), cz = Math.round(z);
            for (int gx = cx - 1; gx <= cx + 1; gx++) {
                for (int gz = cz - 1; gz <= cz + 1; gz++) {
                    if (!hasTree(gx, gz)) continue;
                    float tx = gx + offset(gx, gz, 0) * 0.27f;
                    float tz = gz + offset(gx, gz, 1) * 0.27f;
                    if (Math.hypot(x - tx, z - tz) < playerRadius + 0.20f) return true;
                }
            }
            for (Lamp lamp : STREET_LAMPS) {
                if (Math.hypot(x - lamp.x, z - lamp.z) < playerRadius + 0.13f) return true;
            }
            for (float[] obstacle : STREET_PROP_COLLIDERS) {
                if (Math.hypot(x - obstacle[0], z - obstacle[1]) <
                        playerRadius + obstacle[2]) return true;
            }
            return false;
        }

        private float offset(int x, int z, int salt) {
            return (Math.floorMod(hash(x * 13 + salt * 31, z * 17 - salt * 19), 1000) / 999f) - 0.5f;
        }

        private int hash(int x, int z) {
            int n = x * 374761393 + z * 668265263;
            n = (n ^ (n >>> 13)) * 1274126177;
            return n ^ (n >>> 16);
        }

        private void refreshMovement() {
            walkHeld = false;
            runHeld = false;
            for (int i = 0; i < pointers.size(); i++) {
                int action = pointers.valueAt(i);
                if (action == WALK) walkHeld = true;
                if (action == RUN) runHeld = true;
            }
        }
        private int hitButton(float x, float y) {
            float d = density;
            float r = controlsRadius() * 1.22f;
            float cy = controlsRowY();
            if (Math.hypot(x - (w - 50 * d), y - 105 * d) <= 25 * d) return FLASHLIGHT;
            if (Math.hypot(x - (w - 58 * d), y - turnAroundY()) <= turnAroundRadius() * 1.12f) return TURN_AROUND;
            if (Math.hypot(x - 58 * d, y - cy) <= r) return TURN_LEFT;
            if (Math.hypot(x - 151 * d, y - cy) <= r) return TURN_RIGHT;
            if (Math.hypot(x - (w - 244 * d), y - cy) <= r) return BACK;
            if (Math.hypot(x - (w - 151 * d), y - cy) <= r) return WALK;
            if (Math.hypot(x - (w - 58 * d), y - cy) <= r) return RUN;
            return 0;
        }
        @Override public boolean onTouchEvent(MotionEvent event) {
            int action = event.getActionMasked();
            int index = event.getActionIndex();
            int id = event.getPointerId(index);
            float x = event.getX(index);
            float y = event.getY(index);

            if (action == MotionEvent.ACTION_DOWN || action == MotionEvent.ACTION_POINTER_DOWN) {
                int button = hitButton(x, y);
                if (button == TURN_LEFT) turn(-1);
                else if (button == TURN_RIGHT) turn(1);
                else if (button == TURN_AROUND) turnAround();
                else if (button == FLASHLIGHT) {
                    flashlightOn = !flashlightOn;
                    message = flashlightOn ? "ФОНАРЬ ВКЛЮЧЁН" : "ФОНАРЬ ВЫКЛЮЧЕН";
                    messageTime = 0.8f;
                }
                else if (button == BACK) {
                    toggleFacingDirection();
                } else if (button == WALK || button == RUN) {
                    pointers.put(id, button);
                    refreshMovement();
                }
                return true;
            }
            if (action == MotionEvent.ACTION_UP || action == MotionEvent.ACTION_POINTER_UP) {
                pointers.delete(id);
                refreshMovement();
                performClick();
                return true;
            }
            if (action == MotionEvent.ACTION_CANCEL) {
                pointers.clear();
                refreshMovement();
                return true;
            }
            return true;
        }

        @Override public boolean performClick() {
            super.performClick();
            return true;
        }
    }

    private static final class Building {
        final float x, z, width, depth, rotation, height;
        final float sinRotation, cosRotation;
        final float[] cornerX = new float[4], cornerZ = new float[4];
        final int style;
        Building(float x, float z, float width, float depth, float rotation, float height, int style) {
            this.x = x; this.z = z; this.width = width; this.depth = depth;
            this.rotation = rotation; this.height = height;
            this.sinRotation = (float) Math.sin(rotation);
            this.cosRotation = (float) Math.cos(rotation);
            this.style = Math.floorMod(style, 4);
            for (int i = 0; i < 4; i++) {
                float lx = (i == 1 || i == 2) ? width * 0.5f : -width * 0.5f;
                float lz = i >= 2 ? depth * 0.5f : -depth * 0.5f;
                cornerX[i] = x + lx * cosRotation - lz * sinRotation;
                cornerZ[i] = z + lx * sinRotation + lz * cosRotation;
            }
        }
    }

    private static final class Lamp {
        final float x, z, height;
        Lamp(float x, float z, float height) {
            this.x = x; this.z = z; this.height = height;
        }
    }

    private static final class SpriteFrame {
        final int left, top, right, bottom;
        final float anchorX, leftHandX, leftHandY, rightHandX, rightHandY;
        SpriteFrame(int left, int top, int right, int bottom, float anchorX,
                    float leftHandX, float leftHandY, float rightHandX, float rightHandY) {
            this.left = left;
            this.top = top;
            this.right = right;
            this.bottom = bottom;
            this.anchorX = anchorX;
            this.leftHandX = leftHandX;
            this.leftHandY = leftHandY;
            this.rightHandX = rightHandX;
            this.rightHandY = rightHandY;
        }
    }
    private static final class Entity {
        float x, z, depth;
        int kind, seed;
        Entity(float x, float z, float depth, int kind, int seed) {
            set(x, z, depth, kind, seed);
        }
        void set(float x, float z, float depth, int kind, int seed) {
            this.x = x;
            this.z = z;
            this.depth = depth;
            this.kind = kind;
            this.seed = seed;
        }
    }
}







