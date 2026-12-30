# Licensing and notices

Open Sketchboard 0.4 is a source development candidate. The editor, tests, example, six stock symbols and separate host patch use [GNU GPL version 3 or later](../COPYING). The six vector symbols are defined in [sbassets.pas](../src/sbassets.pas). See [third-party notices](../src/THIRD-PARTY.md) for credits and component terms.

## Templot 5 integration

OpenTemplot2024 copyright (C) 2024 Martin Wynne and OpenTemplot contributors. The [564g patch](../src/host/564g.patch) includes context from that host. Preserve the original notices and licence files when applying it.

On 30 December 2026 the Navvie Draught project prepared these modifications for source review under GPL-3.0-or-later. The patch connects the native editor, replaces the external launch and file exchange, draws artwork on the Trackpad, updates pointer arithmetic, guards unsaved work on quit and adds the AggPas search path. See the [integration guide](../src/host/README.md).

## Component notices

- [AggPas](AggPas.txt) and [JPEG and zlib](JPEG-and-zlib.txt)
- [RSA attribution](RSA-MD5.txt) for the implementation derived from the RSA Data Security, Inc. MD5 Message-Digest Algorithm
- [Free Pascal exception](FPC-exception.txt) and [LGPL 2.1](LGPL-2.1.txt)
- [Lazarus exception](Lazarus-exception.txt) and [Library GPL 2](LGPL-2.0.txt)

Each exception applies only to the units it covers. Distribution of a combined executable remains under review, including the host’s inherited viewer dependencies. This source contribution grants no additional permissions for third-party artwork, branding or the distribution of compiled host packages.
