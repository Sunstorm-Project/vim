PKG_CODE="SSTvim"
VERSION="9.2.0337"
URL="https://github.com/vim/vim/archive/refs/tags/v${VERSION}.tar.gz"
SHA256="3339315fcc08aac6dca2ca40b662aaf3fb91a555c73e74b5cfabc56371f435eb"

build_vim() {
    banner "Building: vim ${VERSION}"
    local dest="${STAGING}/vim"
    rm -rf "$dest" "${WORK}/vim-${VERSION}"

    ensure_deps vim

    download "${URL}" "${SOURCES}/vim-${VERSION}.tar.gz"
    verify_sha256 "${SOURCES}/vim-${VERSION}.tar.gz" "${SHA256}"
    cd "$WORK" && tar xf "${SOURCES}/vim-${VERSION}.tar.gz"

    # Vim does NOT support out-of-tree builds — its configure does "cd src"
    # internally.  Must run configure from the source tree root.
    cd "${WORK}/vim-${VERSION}"

    log "  Configuring vim..."
    source_sst_cache
    ./configure \
        --host="${TARGET}" \
        --build="${BUILD}" \
        --prefix="${PREFIX}" \
        --with-sysroot="${SYSROOT}" \
        --with-x=no \
        --with-features=huge \
        --with-tlib=ncurses \
        --enable-multibyte \
        --disable-gui \
        --disable-gpm \
        --disable-selinux \
        vim_cv_toupper_broken=no \
        vim_cv_terminfo=yes \
        vim_cv_tgetent=zero \
        vim_cv_getcwd_broken=no \
        vim_cv_stat_ignores_slash=no \
        vim_cv_memmove_handles_overlap=yes \
        CC="${CC}" \
        CXX="${CXX}" \
        AR="${AR}" \
        AS="${AS}" \
        LD="${LD}" \
        RANLIB="${RANLIB}" \
        STRIP="${STRIP}" \
        NM="${NM}" \
        CPPFLAGS="${COMMON_CPPFLAGS}" \
        CFLAGS="${COMMON_CFLAGS}" \
        LDFLAGS="${COMMON_LDFLAGS}" \
        LIBS="${COMMON_LIBS} -lncurses -lintl -lrt -lm -liconv" \
        > "${LOGS}/vim-configure.log" 2>&1 \
    || {
        log "  Configure FAILED. Last 50 lines:"
        tail -50 "${LOGS}/vim-configure.log"
        # Preserve autoconf's config.log on failure — vim's initial
        # "C compiler cannot create executables" check hides the real
        # linker error behind autoconf's default stderr suppression.
        # config.log sits in src/ because vim's configure does 'cd src'.
        for cl in config.log src/auto/config.log src/config.log; do
            [ -f "${WORK}/vim-${VERSION}/${cl}" ] && \
                cp "${WORK}/vim-${VERSION}/${cl}" \
                   "${LOGS}/vim-autoconf-$(echo $cl | tr / -).log" && break
        done
        return 1
    }

    # Vim's osdef.sh probes for missing declarations and generates auto/osdef.h,
    # but our override headers provide extra declarations that cause conflicting
    # types (getpid, gettimeofday).  Empty the generated file before building.
    mkdir -p src/auto
    : > src/auto/osdef.h

    # vim's configure NLS probe: if `gettext("Test")` links without any
    # library (Solaris 7 libc has a no-op gettext stub that satisfies the
    # probe), vim assumes no -lintl is needed.  But vim's real code uses
    # ngettext / dgettext / dngettext, which are ONLY in libintl.so.
    #
    # Link order in vim's $(VIMTARGET) rule:
    #   $(CClink) $(ALL_LIB_DIRS) $(LDFLAGS) -o vim $(OBJ) $(ALL_LIBS)
    # Libraries MUST land in $(ALL_LIBS) (after objects) so ld can
    # resolve undefined refs from the objects.  LDFLAGS sits before
    # objects and is closed out by ld before object processing begins,
    # which is why the earlier LDFLAGS="-lintl" attempt failed.
    # auto/config.mk defines LIBS, which is concatenated into ALL_LIBS
    # via config.mk.in — patch that variable specifically.  Also disable
    # link.sh's "drop unused libs" pass via LINK_AS_NEEDED=yes so -lintl
    # isn't stripped out before ngettext references are resolved.
    if [ -f src/auto/config.mk ]; then
        grep -q -- '-lintl' src/auto/config.mk || \
            sed -i -E 's|^(LIBS *= *.*)$|\1 -lintl|' src/auto/config.mk
    fi

    log "  Building vim..."
    # Pass LIBS explicitly so it reaches the $(VIMTARGET) link rule.
    logged_make "${LOGS}/vim-make.log" -j"${NPROC}" \
        LINK_AS_NEEDED=yes \
        LIBS="${COMMON_LIBS} -lncurses -lintl -lrt -lm -liconv" || return 1

    log "  Installing vim to staging..."
    logged_make "${LOGS}/vim-install.log" install DESTDIR="${dest}" || return 1

    pkg_staging "${PKG_CODE}" "${VERSION}" "${dest}" "${PACKAGES_DIR}/vim"
}
