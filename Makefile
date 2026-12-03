PACKAGE_OWNER ?= somi
DCMTK_GIT_REF ?= 23330b73a72d27cd4b5e6b93037d49a309e538bf
DCMTK_VERSION ?= 3.7.0

ifeq ($(GITHUB_ACTIONS),true)
    DEFAULT_REPOSITORY = https://github.com/Shaeto/somi-dcmtk/archive/$(DCMTK_GIT_REF).tar.gz
    DEFAULT_REPO_SOURCE_TYPE = http
else
    DEFAULT_REPOSITORY = https://codeload.sourcecraft.tech/novoscript/somi-dcmtk/tarball/refs/heads/$(DCMTK_GIT_REF)
    DEFAULT_REPO_SOURCE_TYPE = http
endif

REPOSITORY ?= $(DEFAULT_REPOSITORY)
REPO_SOURCE_TYPE ?= $(DEFAULT_REPO_SOURCE_TYPE)

FILENAME = SOURCES/$(PACKAGE_OWNER)-dcmtk-$(DCMTK_GIT_REF).tar.gz

DIST_SUFFIX ?=
DIST_NAME ?= unstable

BUILD_NPROC ?= 16
REAL_NPROC := $(shell nproc)
# Выбираем минимальное значение между BUILD_NPROC и REAL_NPROC
JOBS := $(shell printf "%s\n%s\n" $(BUILD_NPROC) $(REAL_NPROC) | sort -n | head -n1)

BUILD_DIR = build/deb/dcmtk

sources: $(FILENAME)
	rm -f control-stamp

ifeq ($(REPO_SOURCE_TYPE),http)
$(info Download source from http git archive)
$(FILENAME):
	mkdir -p SOURCES
	@/usr/bin/curl -sSL -o "$(FILENAME)" $(REPOSITORY)
	tar -tzf $(FILENAME) > /dev/null || rm -f $(FILENAME)
else ifeq ($(REPO_SOURCE_TYPE),git)
$(info Download source from git archive)
$(FILENAME):
	mkdir -p SOURCES
	git archive --format=tar.gz --remote=$(REPOSITORY) --prefix="$(PACKAGE_OWNER)-dcmtk-$(DCMTK_GIT_REF)/" -o $(FILENAME) $(DCMTK_GIT_REF)
	tar -tzf $(FILENAME) > /dev/null || rm -f $(FILENAME)
else ifeq ($(REPO_SOURCE_TYPE),local)
$(info Use local repositories)
$(SOMI_FILENAME):
	mkdir -p SOURCES
	rm -rf SOURCES/$(SOMI_GIT_REF)
	cd $(SOMI_SRC_REPOSITORY) && git archive -o $(ROOT_DIR)/$(SOMI_FILENAME) --prefix=somi/ $(SOMI_GIT_REF)
	tar -tzf $(SOMI_FILENAME) > /dev/null || rm -f $(SOMI_FILENAME)
else
	exit 1
endif

control-stamp: debian/control.in debian/rules.in
	date >control-stamp

prepare: control-stamp
	if [ -e build ] ; then rm -rf build ; fi
	mkdir -p $(BUILD_DIR)
	ln -s ../../SOURCES/$(PACKAGE_OWNER)-dcmtk-$(DCMTK_GIT_REF).tar.gz build/deb/$(PACKAGE_OWNER)-dcmtk_$(DCMTK_VERSION).orig.tar.gz
	cd $(BUILD_DIR) ; tar --no-same-owner -xzf ../../../SOURCES/$(PACKAGE_OWNER)-dcmtk-$(DCMTK_GIT_REF).tar.gz --strip-components=1
	cp -af debian $(BUILD_DIR)/
	cd $(BUILD_DIR)/debian ; for f in $$(ls -1 *.in | sed -e "s/\.in$$//"); do sed -e "s/\$${package_owner}/$(PACKAGE_OWNER)/g" $$f.in > $$f ; rm -f $$f.in ; done
	cd $(BUILD_DIR)/debian ; for f in $$(ls -1 *.docs *.doc-base *.examples *.manpages *.postinst *.postrm *.preinst *.prerm *.dirs *.install *.lintian-overrides); \
	    do sed -e "s/\$${package_owner}/$(PACKAGE_OWNER)/g" $$f > $(PACKAGE_OWNER)-$$f ; rm -f $$f ; done
	chmod 755 $(BUILD_DIR)/debian/rules
	# Модификация версии в копии debian/changelog
	if [ -n "$(DIST_SUFFIX)" ]; then \
	    cd $(BUILD_DIR) && \
	        BASE_VER=$$(dpkg-parsechangelog -S Version) && \
	        sed -i "1s/($${BASE_VER}) [^;]*/($${BASE_VER}~$(DIST_SUFFIX)) $(DIST_NAME)/" debian/changelog; \
	fi

deb: sources prepare
	@if [ -n "$$DH_BSIGN_KEYID" ]; then apt-get install --no-install-recommends -y bsign ; fi
	@echo "=== Запуск установки зависимостей ==="
	@cd $(BUILD_DIR) && \
	    if sudo mk-build-deps -i -t "apt-get --no-install-recommends -y"; then \
	    echo "=== [УСПЕХ] Зависимости успешно установлены ==="; \
	    echo "Удаляем временный .deb файл..."; \
	    sudo rm -f *build-deps_*_all.deb; \
	else \
	    echo "\n=== [ОШИБКА] Установка завершилась неудачно ==="; \
	    echo "Поиск .deb файла для диагностики..."; \
	    DEB_FILE=$$(ls -t *build-deps_*_all.deb 2>/dev/null | head -n 1); \
	    if [ -z "$$DEB_FILE" ]; then \
		echo "Критическая ошибка: .deb файл не найден в $(BUILD_DIR)/"; \
		exit 1; \
	    fi; \
	    echo "Найден файл: $$DEB_FILE"; \
	    echo "\n=== Запуск симуляции установки для выявления конфликтов ==="; \
	    sudo apt-get install ./$$DEB_FILE --no-install-recommends -s || true; \
	    echo "\n=== Список всех требуемых пакетов из метаданных ==="; \
	    dpkg-deb -I ./$$DEB_FILE | grep -E "Depends:|Полагается на:"; \
	    echo "\nВнимание: Файл $$DEB_FILE оставлен для ручного анализа. Удалите его вручную после исправления ошибок."; \
	    exit 1; \
	fi
	@echo "Используем потоков: $(JOBS) (лимит: $(BUILD_NPROC), доступно: $(REAL_NPROC))"
	cd $(BUILD_DIR) ; CXXFLAGS="-std=c++20" dpkg-buildpackage --build=binary -uc -us -j$(JOBS)

clean:
	rm -f control-stamp
	if [ -e build ] ; then rm -rf build ; fi
	if [ -e $(FILENAME) ] ; then rm -f $(FILENAME) ; fi
