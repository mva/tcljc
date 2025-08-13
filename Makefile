JAVA_HOME ?= ~/local/jdk-classfile
BOOTSTRAP_TCLJ_MDIR ?= ../jvm-stuff/bootstrap-tclj

JAVA_BIN=$(if $(JAVA_HOME),$(JAVA_HOME)/bin/,)
JAVA=$(JAVA_BIN)java
JAVAC=$(JAVA_BIN)javac
JAVAP=$(JAVA_BIN)javap

# Compiler bootstrap is not running long enough for C2 compilation to
# pay off.  Even more so when JVM ergonomics for 8+8+0 cores sets
# CICompilerCount=10 (instead of 8+0+0's 4).
JAVA_ONCE=$(JAVA) -XX:TieredStopAtLevel=1

JAVA_OPTS=-XX:+UseCompactObjectHeaders
#JAVA_OPTS += --enable-preview
#JAVA_OPTS += -XX:+UseG1GC -Xlog:gc*
#JAVA_OPTS += -XX:+UseZGC -XX:+ZGenerational -Xlog:gc*
#JAVA_OPTS += -XX:+UnlockExperimentalVMOptions -XX:+UseEpsilonGC -Xlog:gc*
#JAVA_OPTS += -XX:+UnlockDiagnosticVMOptions -XX:+PrintFlagsFinal

#DET=--deterministic
ifeq ($(findstring /bootstrap-tcljc,$(BOOTSTRAP_TCLJ_MDIR)),)
BOOTSTRAP_STEM=tinyclj
BOOTSTRAP_TCLJ_MAIN=tinyclj.build.main.___
BOOTSTRAP_TCLJ_SOURCE_CORE=../jvm-stuff/tclj-in-tclj/src/tinyclj.core
else
BOOTSTRAP_STEM=tcljc
BOOTSTRAP_TCLJ_MAIN=tcljc.main.___
BOOTSTRAP_TCLJ_SOURCE_CORE=src/tcljc.core
endif

BOOTSTRAP_TCLJ_MOD_RT=$(BOOTSTRAP_TCLJ_MDIR)/$(BOOTSTRAP_STEM).rt
BOOTSTRAP_TCLJ_MOD_CORE=$(BOOTSTRAP_TCLJ_MDIR)/$(BOOTSTRAP_STEM).core
BOOTSTRAP_TCLJ_MOD_COMPILER=$(BOOTSTRAP_TCLJ_MDIR)/$(BOOTSTRAP_STEM).compiler
BOOTSTRAP_TCLJ_OPTS=--class-path $(BOOTSTRAP_TCLJ_MOD_RT):$(BOOTSTRAP_TCLJ_MOD_CORE):$(BOOTSTRAP_TCLJ_MOD_COMPILER) $(JAVA_OPTS) $(BOOTSTRAP_TCLJ_MAIN) $(DET) --parent-loader :platform

# $(BOOT_DEST_DIR) matches the bootstrap compiler's default destination directory
PROJECT_DIR ?= $(notdir $(PWD))
TMP_USER=/tmp/$(USER)
BOOT_DEST_DIR=$(TMP_USER)/$(BOOTSTRAP_STEM)/$(PROJECT_DIR)

TCLJC_DEST_DIR=$(TMP_USER)/tcljc/$(PROJECT_DIR)
TCLJC_MOD_RT=$(TCLJC_DEST_DIR).mdir/tcljc-rt.jar

SOURCE_OPTS=-s $(BOOTSTRAP_TCLJ_MOD_RT) -s  $(BOOTSTRAP_TCLJ_SOURCE_CORE) -s src/tcljc.compiler -s test/tcljc.core -s test/tcljc.compiler
RUN_TESTS_NS=tcljc.run-tests

compile: $(TCLJC_MOD_RT)
	$(JAVA_ONCE) $(BOOTSTRAP_TCLJ_OPTS) -d $(BOOT_DEST_DIR) $(SOURCE_OPTS) $(RUN_TESTS_NS)
watch-and-compile: $(TCLJC_MOD_RT)
	$(JAVA) $(BOOTSTRAP_TCLJ_OPTS) --watch -d $(BOOT_DEST_DIR) $(SOURCE_OPTS) $(RUN_TESTS_NS)

# Call with "make test TEST=<scope>" (with <scope> being "ns-name" or
# "ns-name/var-name") to only run tests from the given namespace or
# var.  Only call this after compile, possibly while one of the
# watch-and-xxx targets is running.
test: $(TCLJC_MOD_RT)
	$(JAVA_ONCE) $(JAVA_OPTS) -cp $(BOOTSTRAP_TCLJ_MOD_RT):$(BOOT_DEST_DIR) $(RUN_TESTS_NS).___
watch-and-test: $(TCLJC_MOD_RT)
	$(JAVA) $(BOOTSTRAP_TCLJ_OPTS) --watch $(SOURCE_OPTS) $(RUN_TESTS_NS)/run

test-tcljc: $(TCLJC_MOD_RT)
	$(JAVA_ONCE) $(BOOTSTRAP_TCLJ_OPTS) -d $(BOOT_DEST_DIR).compile-tcljc-stage0 $(SOURCE_OPTS) tcljc.compile-tcljc/run

clean:
	rm -rf "$(TMP_USER)"/tinyclj "$(TMP_USER)"/tcljc *.class hs_err_pid*.log replay_pid*.log

print-line-count:
	find src/tcljc.compiler/tcljc -name "*.cljt" | xargs wc -l | sort -n

.PHONY: compile watch-and-compile test watch-and-test clean


print-javap:
	rm -f *.class
	$(JAVAC) $(JAVA_OPTS) -source 20 Hello.java
	$(JAVAP) -v -p *.class

TCLJ=$(JAVA) --module-path $(BOOTSTRAP_TCLJ_MDIR) $(JAVA_OPTS) -m $(BOOTSTRAP_STEM).compiler $(DET)
threadlog:
	$(TCLJ) -d :none -s test/tcljc.compiler tcljc.threadlog/-main

########################################################################

TIME_JAVA_ONCE=time -p $(JAVA_ONCE)
TCLJC_MAIN_NS=tcljc.main

bootstrap-fixpoint: $(BOOT_DEST_DIR).stageDI2/DONE
bootstrap-mdir: $(BOOT_DEST_DIR).mdir/DONE
bootstrap-check: $(BOOT_DEST_DIR).rtiowFS/DONE

bootstrap-check-with-tclj:
	$(MAKE) bootstrap-check PROJECT_DIR=tcljc-with-tclj BOOTSTRAP_TCLJ_MDIR=../jvm-stuff/bootstrap-tclj
bootstrap-check-with-tcljc:
	$(MAKE) bootstrap-check PROJECT_DIR=tcljc-with-tcljc BOOTSTRAP_TCLJ_MDIR=../bootstrap-tcljc
bootstrap-check-with-all: \
	bootstrap-check-with-tclj \
	bootstrap-check-with-tcljc

# Naming:
# Dx -- deterministic classfile output but slow compilation
# Fx -- fast compilation but non-deterministic classfile output
# xI -- isolated runtime, i.e. with "--parent-loader :platform"
# xS -- shared runtime, i.e. with default "--parent-loader :system"

# Zero: Build "tcljc" using the bootstrap compiler "tclj-in-tclj".
# Because there is no name collision between the compilers' namespaces
# currently, "tcljc" can be compiled like a regular application using
# the shared runtime setup.  Once tcljc becomes its own bootstrap
# compiler, this must be changed to the isolated runtime setup.
$(BOOT_DEST_DIR).stageZero/DONE: $(wildcard $(BOOTSTRAP_TCLJ_MDIR)/commit-id.txt src/tcljc.compiler/tcljc/*.cljt src/tcljc.compiler/tcljc/*/*.cljt)
	@echo; echo "### $(dir $@)"
	@rm -rf "$(dir $@)"
	$(JAVA_ONCE) $(BOOTSTRAP_TCLJ_OPTS) -d "$(dir $@)" -s $(BOOTSTRAP_TCLJ_MOD_RT) -s $(BOOTSTRAP_TCLJ_SOURCE_CORE) -s src/tcljc.compiler $(TCLJC_MAIN_NS)
	touch "$@"

# DI1: Build "tcljc" using the initial compiler from PREV_DEST_DIR
# (aka the first prerequisite's $< directory).  The initial compiler
# needs BOOTSTRAP_TCLJ_MOD_RT jar to run, but the compiled application
# makes use of TCLJC_MOD_RT.
$(BOOT_DEST_DIR).stageDI1/DONE: $(BOOT_DEST_DIR).stageZero/DONE $(TCLJC_MOD_RT)
	@echo; echo "### $(dir $@)"
	@rm -rf "$(dir $@)"
	$(TIME_JAVA_ONCE) -cp $(BOOTSTRAP_TCLJ_MOD_RT):$(dir $<) $(JAVA_OPTS) $(TCLJC_MAIN_NS).___ --deterministic --parent-loader :platform -d "$(dir $@)" -s $(TCLJC_MOD_RT) -s src/tcljc.core -s src/tcljc.compiler $(TCLJC_MAIN_NS)
	touch "$@"

# DI2: Build "tcljc" using the DI1 compiler from PREV_DEST_DIR (aka
# the first prerequisite's $< directory).
$(BOOT_DEST_DIR).stageDI2/DONE: $(BOOT_DEST_DIR).stageDI1/DONE
	@echo; echo "### $(dir $@)"
	@rm -rf "$(dir $@)"
	$(TIME_JAVA_ONCE) -cp $(TCLJC_MOD_RT):$(dir $<) $(JAVA_OPTS) $(TCLJC_MAIN_NS).___ --deterministic --parent-loader :platform -d "$(dir $@)" -s $(TCLJC_MOD_RT) -s src/tcljc.core -s src/tcljc.compiler $(TCLJC_MAIN_NS)
	touch "$@"
	diff -Nrq "$(dir $<)" "$(dir $@)"

# ------------------------------------------------------------------------
# Use bootstrapped compiler to build modules for runtime, core
# library, and compiler.  Collect the jar files into $(TCLJC_DEST_DIR).mdir.

BUILD_JAVAC=$(JAVAC) --release 21
BUILD_JAVA_ONCE=$(JAVA_ONCE)
BUILD_JAR=$(JAVA_BIN)jar

TINYCLJ_RT_SOURCE := $(sort $(wildcard src/tcljc.rt/*/lang/*.java)) src/tcljc.rt/module-info.java
$(TCLJC_DEST_DIR).mod-tcljc-rt/module-info.class: $(TINYCLJ_RT_SOURCE)
	@echo; echo "### $(dir $@)"
	@rm -rf "$(dir $@)"
	mkdir -p --mode 700 "$(TMP_USER)" "$(dir $@)"
	$(BUILD_JAVAC) -d "$(dir $@)" $^

TINYCLJ_CORE_SOURCE := $(sort $(wildcard src/tcljc.core/*/*.cljt src/tcljc.core/*/*/*.cljt)) src/tcljc.core/module-info.java
$(TCLJC_DEST_DIR).mod-tcljc-core/module-info.class: $(TCLJC_DEST_DIR).mod-tcljc-rt/module-info.class $(TINYCLJ_CORE_SOURCE) $(BOOT_DEST_DIR).stageDI2/DONE
	@echo; echo "### $(dir $@)"
	@rm -rf "$(dir $@)"
	$(BUILD_JAVA_ONCE) -cp $(TCLJC_MOD_RT):$(BOOT_DEST_DIR).stageDI2 $(JAVA_OPTS) $(TCLJC_MAIN_NS).___ --deterministic -d "$(dir $@)" --parent-loader :platform -s $(dir $<) -s src/tcljc.core tinyclj.core.all
	$(BUILD_JAVAC) -p $(dir $<) -d "$(dir $@)" src/tcljc.core/module-info.java

TINYCLJ_COMPILER_SOURCE := $(sort $(wildcard src/tcljc.compiler/*/*.cljt src/tcljc.compiler/*/*/*.cljt)) src/tcljc.compiler/module-info.java
$(TCLJC_DEST_DIR).mod-tcljc-compiler/module-info.class: $(TCLJC_DEST_DIR).mod-tcljc-core/module-info.class $(TINYCLJ_COMPILER_SOURCE) $(BOOT_DEST_DIR).stageDI2/DONE
	@echo; echo "### $(dir $@)"
	@rm -rf "$(dir $@)"
	$(BUILD_JAVA_ONCE) -cp $(TCLJC_MOD_RT):$(BOOT_DEST_DIR).stageDI2 $(JAVA_OPTS) $(TCLJC_MAIN_NS).___ --deterministic -d "$(dir $@)" --parent-loader :platform -s $(TCLJC_DEST_DIR).mod-tcljc-rt -s $(dir $<) -s src/tcljc.compiler $(TCLJC_MAIN_NS)
	$(BUILD_JAVAC) -p $(TCLJC_DEST_DIR).mod-tcljc-rt:$(dir $<) -d "$(dir $@)" src/tcljc.compiler/module-info.java

$(TCLJC_MOD_RT): $(TCLJC_DEST_DIR).mod-tcljc-rt/module-info.class
	@echo; echo "### $@"
	@rm -rf "$(dir $@)"
	mkdir -p --mode 700 "$(dir $@)"
	$(BUILD_JAR) --create --file="$@" -C "$(dir $<)" .

$(TCLJC_DEST_DIR).mdir/DONE: $(TCLJC_MOD_RT) $(TCLJC_DEST_DIR).mod-tcljc-core/module-info.class $(TCLJC_DEST_DIR).mod-tcljc-compiler/module-info.class
	@echo; echo "### $(dir $@)"
	$(BUILD_JAR) --create --file="$(dir $@)"/tcljc-core.jar -C $(TCLJC_DEST_DIR).mod-tcljc-core .
	$(BUILD_JAR) --create --file="$(dir $@)"/tcljc-compiler.jar --main-class=$(TCLJC_MAIN_NS).___ -C $(TCLJC_DEST_DIR).mod-tcljc-compiler/ .
	touch "$@"

# ------------------------------------------------------------------------
# Use bootstrap compiler again, with module jars on classpath.
# Finally, compile and run an application using the jars as modules,
# i.e. from the module path.

DISTRIB_SOURCE_OPTS=-s $(TCLJC_MOD_RT) -s src/tcljc.core -s src/tcljc.compiler
BOOTSTRAP_DISTRIB_TCLJ=$(TIME_JAVA_ONCE) $(JAVA_OPTS) -cp $(TCLJC_DEST_DIR).mdir/\* $(TCLJC_MAIN_NS).___

$(BOOT_DEST_DIR).stageFI1/DONE: $(TCLJC_DEST_DIR).mdir/DONE
	@echo; echo "### $(dir $@)"
	@rm -rf "$(dir $@)"
	$(BOOTSTRAP_DISTRIB_TCLJ) -d "$(dir $@)" --parent-loader :platform $(DISTRIB_SOURCE_OPTS) $(TCLJC_MAIN_NS)
	touch "$@"

$(BOOT_DEST_DIR).stageFI2/DONE: $(BOOT_DEST_DIR).stageFI1/DONE
	@echo; echo "### $(dir $@)"
	@rm -rf "$(dir $@)"
	$(TIME_JAVA_ONCE) -cp $(TCLJC_MOD_RT):$(dir $<) $(JAVA_OPTS) $(TCLJC_MAIN_NS).___ -d "$(dir $@)" --parent-loader :platform $(DISTRIB_SOURCE_OPTS) $(TCLJC_MAIN_NS)
	touch "$@"

$(BOOT_DEST_DIR).rtiowFS/DONE: $(BOOT_DEST_DIR).stageFI2/DONE
	@echo; echo "### $(dir $@)"
	@rm -rf "$(dir $@)"
	$(TIME_JAVA_ONCE) --enable-preview -p $(TCLJC_DEST_DIR).mdir -m tcljc.compiler -d "$(dir $@)" -s test/tcljc.compiler tcljc.rtiow-ref
	@echo "\nRun from class path:"
	$(JAVA) -cp $(TCLJC_DEST_DIR).mdir/\*:$(dir $@) tcljc.rtiow-ref.___ >"$(dir $@)"ray.ppm
	@echo "3cf6c9b9f93edb0de2bc24015c610d78  $(dir $@)ray.ppm" | md5sum -c -
	@echo "\nRun from module path:"
	$(JAVA) -p $(TCLJC_DEST_DIR).mdir --add-modules tcljc.core -cp $(dir $@) tcljc.rtiow-ref.___ >"$(dir $@)"ray.ppm
	@echo "3cf6c9b9f93edb0de2bc24015c610d78  $(dir $@)ray.ppm" | md5sum -c -
	touch "$@"

# ------------------------------------------------------------------------

install-into-bootstrap-tcljc: $(TCLJC_DEST_DIR).mdir/DONE
	$(MAKE) -C ../bootstrap-tcljc pack JAR=$(BUILD_JAR)
	cp -f $(TCLJC_DEST_DIR).mdir/*.jar ../bootstrap-tcljc
	$(MAKE) -C ../bootstrap-tcljc unpack JAR=$(BUILD_JAR)
