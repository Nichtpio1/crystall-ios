// The Crystall mod: better menus for Minecraft, an own HUD, small helpers, and inside it Crystall Metal and Bobby.
plugins {
    id("java")
    id("fabric-loom") version "1.14.10"
}

version = "0.1.0"
group = "net.crystall"

repositories {
    maven("https://maven.fabricmc.net/")
    mavenCentral()
}

// The two mods that travel inside: gradle -Pinside=<folder with crystall-metal.jar and bobby.jar>
val inside = providers.gradleProperty("inside").orNull?.let { file(it) }

// Real Minecraft, played by a script, for the pictures (.github/workflows/mod.yml)
val gametest: SourceSet by sourceSets.creating {
    compileClasspath += sourceSets.main.get().compileClasspath + sourceSets.main.get().output
    runtimeClasspath += sourceSets.main.get().runtimeClasspath
}

loom {
    accessWidenerPath = file("src/main/resources/crystall.accesswidener")
    createRemapConfigurations(gametest)
    mods {
        register("crystall") { sourceSet(sourceSets.main.get()) }
        register("crystall-test") { sourceSet(gametest) }
    }
    runs {
        register("pictures") {
            client()
            source(gametest)
            property("fabric.client.gametest")
            property("fabric.client.gametest.disableNetworkSynchronizer")
            programArgs("--width", providers.gradleProperty("w").getOrElse("1600"), "--height", providers.gradleProperty("h").getOrElse("1100"))
            runDir(providers.gradleProperty("runDir").getOrElse("run"))
        }
    }
}

dependencies {
    minecraft("com.mojang:minecraft:1.21.11")
    mappings("net.fabricmc:yarn:1.21.11+build.4:v2")
    modImplementation("net.fabricmc:fabric-loader:0.20.1")
    "modGametestImplementation"("net.fabricmc.fabric-api:fabric-api:0.141.6+1.21.11")
    inside?.listFiles { f -> f.name.endsWith(".jar") }?.sorted()?.forEach { include(files(it)) }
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
    inputs.property("version", project.version)
    filesMatching("fabric.mod.json") { expand(mapOf("version" to project.version)) }
}

tasks.withType<org.gradle.api.tasks.bundling.Jar>().configureEach { archiveBaseName.set("crystall") }
