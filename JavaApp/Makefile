# Prerequisite variables
SOURCEDIR := src
OUTPUTDIR := build

SOURCES := $(shell find $(SOURCEDIR) -type f -name '*.java')
CLASSES := $(SOURCES:$(SOURCEDIR)/%.java=$(OUTPUTDIR)/%.class)

TARGETS := $(shell find $(SOURCEDIR) -mindepth 1 -maxdepth 1 -type d)
TARGETS := $(TARGETS:$(SOURCEDIR)/%=$(OUTPUTDIR)/%.jar)

# Add all jars to classpath and allow compiling with private API
# -implicit:none: every source has its own rule, and the parallel javac runs used to rewrite each
# other's class files (and copy them half-written), which left empty classes behind
JCFLAGS := -cp "$(subst $() $(),:,$(wildcard $(SOURCEDIR)/*/):$(wildcard libs/*/*.jar))" -XDignore.symbol.file -implicit:none

all: $(TARGETS)
	
# Sometimes the CI produces empty class file resulting in broken jar, so we check and abort here
# After the classes, not next to them: a file that is being copied is empty for a moment
check_empty_classes: $(CLASSES)
	@set -e
	@echo "Checking for empty class files"
	$(eval EMPTY_CLASSES := $(shell find $(OUTPUTDIR) -name '*.class' -size 0))
	@if [ -n "$(EMPTY_CLASSES)" ]; then \
		echo "Error: found empty class files in $@: $(EMPTY_CLASSES)"; \
		exit 1; \
	fi

# Rules for building java class
$(CLASSES): $(OUTPUTDIR)/%.class: $(SOURCEDIR)/%.java
	@set -e
	$(eval TARGET=$(word 2, $(subst /, ,$@)))
	@mkdir -p $(OUTPUTDIR)/classes
	@mkdir -p $(dir $@)
	@echo "Compiling $<"
	@$(BOOTJDK)/javac $(JCFLAGS) -d $(OUTPUTDIR)/classes $<
	$(eval CLS=$(@:$(OUTPUTDIR)/$(TARGET)/%.class=$(OUTPUTDIR)/classes/%))
	@cp "$(CLS).class" $(dir $@)/
	@for f in "$(CLS)"\$$*.class; do if [ -e "$$f" ]; then cp "$$f" $(dir $@)/; fi; done

$(OUTPUTDIR)/launcher.jar: $(CLASSES) check_empty_classes
	@set -e
	@echo "Creating $@"
	@$(BOOTJDK)/jar -cf $@ -C $(basename $@) .

$(OUTPUTDIR)/lwjgl.jar: $(CLASSES) check_empty_classes
	@set -e
	@echo "Creating $@"
	@mkdir -p $(OUTPUTDIR)/lwjgl_lib
	@cd $(OUTPUTDIR)/lwjgl_lib && find ../../libs/lwjgl -name 'lwjgl*.jar' -exec $(BOOTJDK)/jar -xf {} \; && rm -rf META-INF
	@cp -R $(OUTPUTDIR)/lwjgl/* $(OUTPUTDIR)/lwjgl_lib/
	@cp -R $(SOURCEDIR)/lwjgl/META-INF $(OUTPUTDIR)/lwjgl_lib/
	@$(BOOTJDK)/jar -cf $@ -C $(OUTPUTDIR)/lwjgl_lib .
	@# For Cleanroom 0.7, which brings LWJGL 2's classes itself: the same jar without Crystall's own. Not named
	@# .jar, so the "libs/*" classpath of every other game does not take it
	@rm -rf $(OUTPUTDIR)/lwjgl_cleanroom && cp -R $(OUTPUTDIR)/lwjgl_lib $(OUTPUTDIR)/lwjgl_cleanroom
	@cd $(OUTPUTDIR)/lwjgl_cleanroom && $(BOOTJDK)/jar -tf ../../libs/lwjgl/lwjgl-lwjglx.jar | grep '\.class$$' | while read -r f; do rm -f "$$f"; done
	@cd $(OUTPUTDIR)/lwjgl_cleanroom && rm -f org/lwjgl/LWJGLException.class org/lwjgl/openal/ALCcontext.class org/lwjgl/openal/ALCdevice.class
	@$(BOOTJDK)/jar -cf $(OUTPUTDIR)/lwjgl-cleanroom.zip -C $(OUTPUTDIR)/lwjgl_cleanroom .

$(OUTPUTDIR)/patchjna_agent.jar: $(CLASSES)
	@set -e
	@mv $(basename $@)/com/sun/jna/Platform.class $(basename $@)/com/sun/jna/Platform.class.patch
	@echo "Creating $@"
	@$(BOOTJDK)/jar -cfm $@ $(SOURCEDIR)/patchjna_agent.txt -C $(basename $@) .

clean:
	rm -rf $(OUTPUTDIR)

.SUFFIXES: .java
.PHONY: all clean check_empty_classes
