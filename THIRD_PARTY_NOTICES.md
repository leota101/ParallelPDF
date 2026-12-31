# Third-party notices

The MIT license in the project root covers ParallelPDF's original code. Components in the XPI retain their own licenses. See [scripts/deps.lock.json](scripts/deps.lock.json) for exact sources, versions and SHA-256 values. The source repository does not vendor these binaries.

| Component | Distribution | License and notices in the XPI |
| --- | --- | --- |
| [CPython](https://www.python.org/downloads/release/python-31411/) 3.14.11 Windows embeddable x64 | Standard runtime with a custom module search path | win/LICENSE.txt, PSF and included third-party notices |
| [pypdfium2](https://pypi.org/project/pypdfium2/5.16.1/) 5.16.1 and PDFium 161.0.8216.0 | Win64 wheel and native PDFium | notices/pypdfium2-*.dist-info/licenses, including BSD, Apache and dependency notices |
| [pypdf](https://pypi.org/project/pypdf/7.4.2/) 7.4.2 | Pure Python modules | BSD-3-Clause, notices/pypdf-*.dist-info/licenses |
| [fontTools](https://pypi.org/project/fonttools/4.69.1/) 4.69.1 | Font instancing and subsetting | MIT, notices/fonttools-*.dist-info/licenses |
| [Noto Sans SC](https://github.com/google/fonts/tree/a85815a42757630ce188fdad368c2dfc444d4773/ofl/notosanssc) | Static regular instance, unused layout tables removed, subset embedded per PDF | SIL Open Font License 1.1, notices/NotoSansSC-OFL.txt |
| [PyWinRT](https://github.com/pywinrt/pywinrt) 4.2.1 and Windows projections | Local OCR integration | MIT, notices/winrt_*.dist-info/licenses |
| [typing_extensions](https://pypi.org/project/typing-extensions/) 4.16.0 | Python compatibility helpers | PSF-2.0, notices/typing_extensions-*.dist-info/licenses |

Noto Sans SC is copyright 2014–2021 Adobe, with Reserved Font Name “Source”. Its original copyright, license and conditions travel with the package. The Swift engine uses Apple system frameworks. Windows OCR calls Windows components installed on the user's computer. No Windows system fonts, journal articles or API credentials are shipped.
