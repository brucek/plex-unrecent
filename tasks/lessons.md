# Lessons

- Name command-line utilities for the user's everyday invocation pattern early;
  for related commands, a shared suffix supports predictable tab completion.
- Never close a pipe early on a large writer (`| head`, or awk `exit`): where SIGPIPE is
  ignored, the writer prints "Broken pipe" errors. Read all input instead, and test with
  `trap '' PIPE`.
- Search by whole-title edit distance alone misses partial titles. Test search with the
  first words, middle words and a typo, not only full titles.
- Don't use `$(...)` inside a per-title loop. Each one starts a process, about 2.7 ms on
  Monolith, which adds up to seconds across the library.
