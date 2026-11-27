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

Run `swift run -c release --package-path Benchmarks VisibleEditorBenchmark`
from a graphical login session to measure edits at the end of the
530,000-byte generated fixture. The window is shown and scrolled to the end;
each sample resets the source and warms layout and display before timing. Three
warmups precede 11 samples (so p95 is the maximum). The timer stops when the
synchronous operation returns. The plain AppKit replacement measures the cost
of inserting text directly through NSTextView. Editor acceptance is measured both immediately after setup and after
requesting choices, to distinguish a cold request from the usual presentation
flow. Highlight and noncontiguous-layout variants help isolate costs; compare
runs on the same hardware and revision, and use Instruments for attribution.
