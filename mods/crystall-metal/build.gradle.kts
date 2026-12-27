// Crystall Metal: Minecraft's graphics device written for Apple's Metal (native/), without OpenGL.
plugins {
    id("java")
    id("fabric-loom") version "1.14.10"
}

version = "0.1.0"

// 1.21.10: gradle -Pmc=1.21.10 -Psources=<the folder older.py made>
val mc = providers.gradleProperty("mc").getOrElse("1.21.11")
val mappingsBuild = mapOf("1.21.11" to "4", "1.21.10" to "3", "1.21.9" to "1", "1.21.8" to "1", "1.21.7" to "8", "1.21.6" to "1").getValue(mc)
val fabricApi = mapOf("1.21.11" to "0.141.6+1.21.11", "1.21.10" to "0.138.4+1.21.10", "1.21.9" to "0.134.1+1.21.9", "1.21.8" to "0.136.1+1.21.8", "1.21.7" to "0.129.0+1.21.7", "1.21.6" to "0.128.2+1.21.6").getValue(mc)
val sources = file(providers.gradleProperty("sources").getOrElse("."))
sourceSets.main {
    java.setSrcDirs(listOf(sources.resolve("src/main/java")))
    resources.setSrcDirs(listOf(sources.resolve("src/main/resources")))
}
group = "net.crystall"

repositories {
    maven("https://maven.fabricmc.net/")
    mavenCentral()
}

// Real Minecraft, played by a script, for the test build (.github/workflows/metal.yml)
val gametest: SourceSet by sourceSets.creating {
    compileClasspath += sourceSets.main.get().compileClasspath + sourceSets.main.get().output
    runtimeClasspath += sourceSets.main.get().runtimeClasspath
    java.setSrcDirs(listOf(sources.resolve("src/gametest/java")))
    resources.setSrcDirs(listOf(sources.resolve("src/gametest/resources")))
}

loom {
    createRemapConfigurations(gametest)
    mods {
        register("crystall-metal") { sourceSet(sourceSets.main.get()) }
        register("crystall-metal-test") { sourceSet(gametest) }
    }
    runs {
        register("pictures") {
            client()
            source(gametest)
            property("fabric.client.gametest")
            // It takes a slow computer for a mistake and stops the server
            property("fabric.client.gametest.disableNetworkSynchronizer")
            property("crystall.metal.lib", providers.gradleProperty("metalLib").getOrElse("off"))
            property("crystall.test.packs", providers.gradleProperty("packs").getOrElse("false"))
            property("crystall.bench", providers.gradleProperty("bench").getOrElse("false"))
            property("crystall.bench.far", providers.gradleProperty("far").getOrElse("12"))
            property("crystall.test.times", providers.gradleProperty("times").getOrElse("times.txt"))
            programArgs("--width", providers.gradleProperty("w").getOrElse("1280"), "--height", providers.gradleProperty("h").getOrElse("720"))
            runDir(providers.gradleProperty("runDir").getOrElse("run"))
        }
    }
}

dependencies {
    minecraft("com.mojang:minecraft:$mc")
    mappings("net.fabricmc:yarn:$mc+build.$mappingsBuild:v2")
    modImplementation("net.fabricmc:fabric-loader:0.20.1")
    compileOnly("org.jspecify:jspecify:1.0.0")
    "modGametestImplementation"("net.fabricmc.fabric-api:fabric-api:$fabricApi")
}

java {
    sourceCompatibility = JavaVersion.VERSION_21
    targetCompatibility = JavaVersion.VERSION_21
}

tasks.withType<JavaCompile>().configureEach {
    options.encoding = "UTF-8"
    options.release.set(21)
}

tasks.processResources {
    // The mod for Macs brings its engine along (mac.sh)
    providers.gradleProperty("macLib").orNull?.let { from(it) { into("crystall") } }
    inputs.property("version", project.version)
    // Else Gradle takes the files of the other kind for finished
    inputs.property("kind", listOf("nested", "android").filter { providers.gradleProperty(it).isPresent }.joinToString())
    filesMatching("fabric.mod.json") {
        expand(mapOf("version" to project.version))
        // gradle -Pnested=true: for the inside of the Crystall mod, which also has to start next to Sodium (MetalPlugin)
        if (providers.gradleProperty("nested").isPresent) {
            var skip = false
            filter { line ->
                if (line.contains("\"breaks\"")) skip = true
                if (skip) (if (line.trim() == "}") { skip = false; "\"suggests\": {}" } else "") else line
            }
        }
        // gradle -Pandroid=true: the same mod for Crystall for Android, where the engine in vulkan/ draws
        if (providers.gradleProperty("android").isPresent) {
            filter { it.replace("Crystall Metal", "Crystall Vulkan").replace("Apple's Metal", "Vulkan").replace("crystall-ios", "Crystall-android") }
        }
    }
}

tasks.withType<org.gradle.api.tasks.bundling.Jar>().configureEach {
    archiveBaseName.set(if (mc == "1.21.11") "crystall-metal" else "crystall-metal-$mc")
}
