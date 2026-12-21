# OpenJPEG, vendored

- Project: OpenJPEG, <https://github.com/uclouvain/openjpeg>
- Version: 2.5.4 (tag `v2.5.4`)
- Source: `src/lib/openjp2` of the release archive
  `https://github.com/uclouvain/openjpeg/archive/refs/tags/v2.5.4.tar.gz`
  (SHA-256 `a695fbe19c0165f295a8531b1e4e855cd94d0875d2f88ec4b61080677e27188a`)
- License: BSD 2-Clause, the upstream `LICENSE` file is in this folder.

The `.c` and `.h` files are byte for byte the upstream files. Left out because
they are not needed for decoding: `bench_dwt.c`, `test_sparse_array.c`,
`t1_generate_luts.c`, `t1_ht_generate_luts.c`, the JPIP index managers
(`cidx_manager.*`, `phix_manager.c`, `ppix_manager.c`, `thix_manager.c`,
`tpix_manager.c`, `indexbox_manager.h`) and the CMake files.

`opj_config.h` and `opj_config_private.h`, which CMake generates upstream, are
written by hand in `../../config/`.

To update: replace the files with those of the new release, update the version
in `../../config/opj_config.h`, `opj_config_private.h`, this file and
`THIRD_PARTY_NOTICES.md`, and run the tests.
