// Crystall Metal: Minecraft's graphics device written for Apple's Metal (native/), without OpenGL.
plugins {
    id("java")
    id("fabric-loom") version "1.14.10"
}

version = "0.1.0"

// -Pmc=1.21.10: the files of src/1.21.10 stand in for those of the same name in src/main
val mc = providers.gradleProperty("mc").getOrElse("1.21.11")
val mappingsBuild = mapOf("1.21.11" to "4", "1.21.10" to "3").getValue(mc)
val fabricApi = mapOf("1.21.11" to "0.141.6+1.21.11", "1.21.10" to "0.138.4+1.21.10").getValue(mc)
val older = file("src/$mc/java")
if (older.isDirectory) sourceSets.main {
    java.srcDir(older)
    val replaced = fileTree(older).files.map { it.relativeTo(older).invariantSeparatorsPath }.toSet()
    val common = file("src/main/java")
    java.exclude { it.file.startsWith(common) && !it.isDirectory && it.file.relativeTo(common).invariantSeparatorsPath in replaced }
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
    "modGametestImplementation"("net.fabricmc.fabric-api:fabric-api:$fabricApi")
}

java {
    sourceCompatibility = JavaVersion.VERSION_21
    targetCompatibility = JavaVersion.VERSION_21
}

tasks.withType<JavaCompile>().configureEach {
    options.encoding = "UTF-8"
    options.release.set(21)
    options.compilerArgs.addAll(listOf("-Xmaxerrs", "1000"))
}

tasks.processResources {
    inputs.property("version", project.version)
    filesMatching("fabric.mod.json") {
        expand(mapOf("version" to project.version))
    }
}

tasks.withType<org.gradle.api.tasks.bundling.Jar>().configureEach {
    archiveBaseName.set("crystall-metal")
}
