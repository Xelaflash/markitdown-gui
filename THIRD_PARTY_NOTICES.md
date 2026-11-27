# Third-party notices

MarkItDown GUI uses the following open-source software.

## uv

- Project: https://github.com/astral-sh/uv
- Copyright (c) Astral Software Inc.
- License: MIT or Apache-2.0, at your option
- How it is used: the `uv` binary is downloaded at build time (checksum-verified),
  bundled inside the app, and used to install Python and MarkItDown on first launch.
- License texts: [`licenses/uv-LICENSE-MIT`](licenses/uv-LICENSE-MIT),
  [`licenses/uv-LICENSE-APACHE`](licenses/uv-LICENSE-APACHE)

## MarkItDown

- Project: https://github.com/microsoft/markitdown
- Copyright (c) Microsoft Corporation
- License: MIT
- How it is used: installed on first launch into
  `~/Library/Application Support/markitdown-gui/` and run as a command-line tool
  to convert files. It is not redistributed with this repository or app.
- License text: [`licenses/markitdown-LICENSE`](licenses/markitdown-LICENSE)

## Python and MarkItDown's dependencies

Python (a uv-managed build) and MarkItDown's Python dependencies are downloaded
by uv from their official sources on first launch. Each is covered by its own
license, found in the installed packages under
`~/Library/Application Support/markitdown-gui/`.
