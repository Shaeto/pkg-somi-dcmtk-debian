PACKAGE_OWNER ?= somi
DCMTK_GIT_REF ?= c91ad4c489a119d497024ae28a3441568b530717
DCMTK_VERSION ?= 3.7.0
REPOSITORY ?= https://codeload.sourcecraft.tech/evgeny-sabelskiy/somi-dcmtk/tarball/refs/heads/$(DCMTK_GIT_REF)
REPO_SOURCE_TYPE = http
FILENAME = SOURCES/$(PACKAGE_OWNER)-dcmtk-$(DCMTK_GIT_REF).tar.gz

sources: $(FILENAME)
	rm -f control-stamp

ifeq ($(REPO_SOURCE_TYPE),http)
$(info Download source from http git archive)
$(FILENAME):
	mkdir -p SOURCES
	@/usr/bin/curl -sSL -o "$(FILENAME)" $(REPOSITORY)
	tar -tzf $(FILENAME) || rm -f $(FILENAME)
else ifeq ($(REPO_SOURCE_TYPE),git)
$(info Download source from git archive)
$(FILENAME):
	mkdir -p SOURCES
	git archive --format=tar.gz --remote=$(REPOSITORY) --prefix="$(PACKAGE_OWNER)-dcmtk-$(DCMTK_GIT_REF)/" -o $(FILENAME) $(DCMTK_GIT_REF)
	tar -tzf $(FILENAME) || rm -f $(FILENAME)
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
	mkdir -p build/deb/dcmtk
	ln -s ../../SOURCES/$(PACKAGE_OWNER)-dcmtk-$(DCMTK_GIT_REF).tar.gz build/deb/$(PACKAGE_OWNER)-dcmtk_$(DCMTK_VERSION).orig.tar.gz
	cd build/deb/dcmtk ; tar -xzf ../../../SOURCES/$(PACKAGE_OWNER)-dcmtk-$(DCMTK_GIT_REF).tar.gz --strip-components=1
	cp -af debian build/deb/dcmtk
	cd build/deb/dcmtk/debian ; for f in $$(ls -1 *.in | sed -e "s/\.in$$//"); do sed -e "s/\$${package_owner}/$(PACKAGE_OWNER)/g" $$f.in > $$f ; rm -f $$f.in ; done
	cd build/deb/dcmtk/debian ; for f in $$(ls -1 *.docs *.doc-base *.examples *.manpages *.postinst *.postrm *.preinst *.prerm *.dirs *.install *.lintian-overrides); \
	    do sed -e "s/\$${package_owner}/$(PACKAGE_OWNER)/g" $$f > $(PACKAGE_OWNER)-$$f ; rm -f $$f ; done
	chmod 755 build/deb/dcmtk/debian/rules

deb: sources prepare
	@if [ -n "$$DH_BSIGN_KEYID" ]; then apt-get install --no-install-recommends -y bsign ; fi
	@echo "=== Запуск установки зависимостей ==="
	@cd build/deb/dcmtk && \
	    if sudo mk-build-deps -i -t "apt-get --no-install-recommends -y"; then \
	    echo "=== [УСПЕХ] Зависимости успешно установлены ==="; \
	    echo "Удаляем временный .deb файл..."; \
	    sudo rm -f *build-deps_*_all.deb; \
	else \
	    echo "\n=== [ОШИБКА] Установка завершилась неудачно ==="; \
	    echo "Поиск .deb файла для диагностики..."; \
	    DEB_FILE=$$(ls -t build/deb/dcmtk/*build-deps_*_all.deb 2>/dev/null | head -n 1); \
	    if [ -z "$$DEB_FILE" ]; then \
		echo "Критическая ошибка: .deb файл не найден в build/deb/dcmtk/"; \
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
	cd build/deb/dcmtk ; CXXFLAGS="-std=c++20" dpkg-buildpackage --build=binary -uc -us -j$(shell nproc) -P$(DCMTK_BUILD_PROFILES)

clean:
	rm -f control-stamp
	if [ -e build ] ; then rm -rf build ; fi
	if [ -e $(FILENAME) ] ; then rm -f $(FILENAME) ; fi
