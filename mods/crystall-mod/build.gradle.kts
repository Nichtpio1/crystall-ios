// The Crystall mod: better menus for Minecraft, an own HUD, small helpers, and inside it Crystall Metal and Bobby.
plugins {
    id("java")
    id("fabric-loom") version "1.14.10"
}

version = "0.2.0"

// Older ones: gradle -Pmc=1.21.10
val mc = providers.gradleProperty("mc").getOrElse("1.21.11")
val mappingsBuild = mapOf("1.21.11" to "4", "1.21.10" to "3", "1.21.8" to "1").getValue(mc)
val fabricApiVersion = mapOf("1.21.11" to "0.141.6+1.21.11", "1.21.10" to "0.138.4+1.21.10", "1.21.8" to "0.136.1+1.21.8").getValue(mc)
group = "net.crystall"

repositories {
    maven("https://maven.fabricmc.net/")
    mavenCentral()
    exclusiveContent {
        forRepository { maven("https://api.modrinth.com/maven") }
        filter { includeGroup("maven.modrinth") }
    }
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

val fabricApi: Configuration by configurations.creating { isTransitive = false }

dependencies {
    minecraft("com.mojang:minecraft:$mc")
    mappings("net.fabricmc:yarn:$mc+build.$mappingsBuild:v2")
    modImplementation("net.fabricmc:fabric-loader:0.20.1")
    "modGametestImplementation"("net.fabricmc.fabric-api:fabric-api:$fabricApiVersion")
    fabricApi("net.fabricmc.fabric-api:fabric-api:$fabricApiVersion")
    // The part that plays the test is not in the Fabric API one downloads
    if (mc == "1.21.11") fabricApi("net.fabricmc.fabric-api:fabric-client-gametest-api-v1:4.3.5+bfe9fcf43e")
    // gradle -Pbeside=maven.modrinth:sodium:…,maven.modrinth:iris:…: other mods for the start with the finished file
    providers.gradleProperty("beside").orNull?.split(",")?.filter { it.isNotBlank() }?.forEach { fabricApi(it) }
}

java {
    sourceCompatibility = JavaVersion.VERSION_21
    targetCompatibility = JavaVersion.VERSION_21
}

tasks.withType<JavaCompile>().configureEach {
    options.encoding = "UTF-8"
    options.release.set(21)
}

// The Crystall shader (mods/crystall-shader), as one file in shaderpacks
val shader by tasks.registering(Exec::class) {
    val file = layout.buildDirectory.file("shader/crystall-shader.zip")
    val source = file("../crystall-shader")
    inputs.dir(source.resolve("shaders"))
    inputs.file(source.resolve("make.py"))
    outputs.file(file)
    doFirst { file.get().asFile.parentFile.mkdirs() }
    commandLine(if (System.getProperty("os.name").startsWith("Windows")) "python" else "python3", source.resolve("make.py").path, "zip", file.get().asFile.path)
}

tasks.processResources {
    from(shader)
    inputs.property("version", project.version)
    filesMatching("fabric.mod.json") { expand(mapOf("version" to project.version)) }
}

tasks.withType<org.gradle.api.tasks.bundling.Jar>().configureEach { archiveBaseName.set("crystall") }

tasks.remapJar {
    inside?.let { folder -> nestedJars.from(fileTree(folder) { include("*.jar") }) }
}

// The finished file, with everything inside, started like the launcher does: gradle runFinished
val testJar by tasks.registering(org.gradle.api.tasks.bundling.Jar::class) {
    from(gametest.output)
    archiveClassifier.set("test-dev")
    destinationDirectory.set(layout.buildDirectory.dir("test"))
}
val remapTestJar by tasks.registering(net.fabricmc.loom.task.RemapJarTask::class) {
    inputFile.set(testJar.flatMap { it.archiveFile })
    archiveClassifier.set("test")
    destinationDirectory.set(layout.buildDirectory.dir("test"))
    addNestedDependencies.set(false)
}
tasks.register<net.fabricmc.loom.task.prod.ClientProductionRunTask>("runFinished") {
    mods.from(tasks.remapJar, remapTestJar, fabricApi)
    jvmArgs.addAll("-Dfabric.client.gametest", "-Dfabric.client.gametest.disableNetworkSynchronizer")
    providers.gradleProperty("metal").orNull?.let { jvmArgs.add("-Dcrystall.metal.lib=$it") }
    programArgs.addAll("--width", providers.gradleProperty("w").getOrElse("1600"), "--height", providers.gradleProperty("h").getOrElse("1100"))
    runDir.set(file(providers.gradleProperty("runDir").getOrElse("run")))
    useXVFB.set(false)
}
