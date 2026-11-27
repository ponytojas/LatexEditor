# Editor benchmark

Run on a Mac from a graphical login session.

```sh
git rev-parse --short HEAD
git status --short
swift --version
sysctl -n hw.model
swift run -c release --package-path Benchmarks EditorBenchmark
```

Pass one or more UTF-8 files after `EditorBenchmark` to use local fixtures.
With no files, the harness generates small and large documents from a checked-in
LaTeX fragment. For continuity with the original Refract measurements, pass
the concatenated main file and section files of each template, followed by
separate files containing each assembled template repeated 100 times.

The harness reports the median and 95th percentile of 31 measurements following
five warmups. It measures synchronous core and AppKit operations. Paste uses the
same replacement API as typing with a multi-line payload. A burst measures eight
consecutive edits. Undo includes the responder method and syntax refresh.
The harness keeps setup, correctness checks and restoration outside the timed
interval. Completion uses a command appended to each document and can be
unavailable when the fixture ends in an unfinished literal environment.

Compare equivalent workloads on the same hardware and retain the revision and
dirty status with each result. Input delivery, visible scrolling, actual frame
presentation and Refract's WebKit bridge require a visible app and an Instruments
trace. Timing limits are hardware-dependent and the CI workflow checks the
harness build.

## Visible editor

```sh
swift run -c release --package-path Benchmarks VisibleEditorBenchmark [file.tex ...]
```

Run from a graphical login session with other demanding apps closed, since
WindowServer and GPU contention change the results. With no files, the harness
generates a 530,000-byte fixture with 2,000 verbatim blocks. Local manuscripts
stay outside the repository.

For each fixture the harness prints the machine, macOS version, main display
refresh rate, size, line count, longest line and verbatim blocks. It then runs
the same workloads in a plain `NSTextView` control and in `LaTeXTextView`:

- a key at the end and in the middle, sent as key events through
  `NSWindow.sendEvent`;
- an eight-key burst in the middle, reported per key;
- a multi-line paste;
- completion acceptance after presenting choices (a plain replacement in the
  control);
- scrolling from the end to the middle.

Each sample resets the source, scrolls to the caret, and warms layout and display
before timing. Three warmups precede 11 samples, so p95 is the slowest sample.

Every workload reports two intervals:

- **operation:** ends when the synchronous call returns;
- **with display:** adds synchronous layout, `displayIfNeeded` and a Core
  Animation flush. It approximates event-to-draw. Presentation by WindowServer
  is outside it.

Exact text is checked after every sample, outside the timed interval. The
physical footprint is printed before and after each view's workloads, and after
ten alternating document replacements.

Judge the editor by its difference from the control, and compare variants in
alternating (ABBA) runs on the same machine.
