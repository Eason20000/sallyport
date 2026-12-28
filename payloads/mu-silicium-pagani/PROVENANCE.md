# Mu-Silicium pagani bundled payload provenance

This directory is the offline UEFI payload bundled in the Sallyport KernelSU
module zip. It is the Mu-Silicium ESP loader boot image (`ANDROID!` header v4)
used for the pagani bring-up slot experiment.

- Source artifact (local bring-up workspace, not in git):
  `$W/m6.1/sallyport-phase1-20261227/mu-silicium-pagani-padded.img`
  (100,663,296 B, sha256 `cfa93cd10f81e73eed43b061492155cec52c1b7cfeb93f18618d9f44adfaacad`)
- Raw image extracted as the non-zero prefix of the zero-padded artifact:
  - size: 2,502,656 B
  - sha256: `bc00ecb5794c7a336aad5ddc87d4995e5ebedd45f78ca19922d0b404de2b338d`
  - header: `ANDROID!`, header_version 4
- Installed slot image is the raw image zero-padded to 100,663,296 B; its full
  partition sha256 must equal `cfa93cd1...` above.
- Upstream/fork source: `Eason20000/Mu-Silicium` pagani ESP loader branches
  (`pagani/esp`, `pagani/m5.1` family; see `pagani-flake` docs/assets). A
  reproducible build pipeline from a pinned Mu-Silicium commit is still a
  follow-up; this manifest records the exact currently deployed bytes so
  switches are checked against the bundle until that pipeline replaces it.
