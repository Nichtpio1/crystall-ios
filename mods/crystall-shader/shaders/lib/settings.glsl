// What the player can change. The numbers in [] are the choices the menus of Crystall, Iris and OptiFine offer.

#define SHADOWS // Shadows of the sun and the moon
#define SHADOW_SOFT 1 // Soft edges of shadows [0 1 2]
//#define COLORED_SHADOWS // Stained glass throws coloured light
const int shadowMapResolution = 1536; // Sharpness of shadows [1024 1536 2048 3072 4096]
const float shadowDistance = 96.0; // How far shadows reach, in blocks [48.0 64.0 96.0 128.0 160.0 192.0]

#define WATER_REFLECTION 2 // 0: sky only, 1: also the land, 2: the land, fine [0 1 2]
#define WATER_WAVES 1.0 // Height of the waves [0.0 0.5 0.75 1.0 1.25 1.5 2.0]
#define WATER_CLEAR 1.0 // How far one sees into the water [0.4 0.7 1.0 1.5 2.5]
#define WATER_CAUSTICS // Light dancing on the ground under water
#define WATER_DROPS // Drops on the view after diving, and in the rain
#define SHINY_BLOCKS // Ice, snow, polished stone and metal mirror the world
#define RAIN_PUDDLES // Wet ground and puddles in the rain

#define CLOUDS 2 // 0: none, 1: flat, 2: with depth [0 1 2]
#define CLOUD_HEIGHT 230.0 // [140.0 170.0 200.0 230.0 260.0]
#define GODRAYS // Rays of light in the air
#define BLOOM // Bright things glow a little
#define AO // Darker corners
#define TAA // Smooth edges
#define WAVING_PLANTS // Grass and flowers move in the wind
#define WAVING_LEAVES // Leaves move in the wind
//#define DEPTH_BLUR // What is far away from the focus gets blurry
//#define MOTION_BLUR // Fast turns get blurry

#define BRIGHTNESS 1.0 // [0.6 0.7 0.8 0.9 1.0 1.1 1.2 1.35 1.5]
#define SATURATION 1.1 // [0.0 0.5 0.8 0.9 1.0 1.05 1.1 1.2 1.35]
#define FOG 1.0 // Haze in the distance [0.0 0.5 1.0 1.5 2.0]
#define SHARPEN 1 // [0 1 2]
