# Leak checking for Objective-C tests
<!-- Keywords: test, testing, leak, leaks, objc, objective-c -->

> Have you enabled vibecoding with `mulle-sde vibecoding on` ?

Run test with:

``` bash
mulle-sde -DMULLE_TESTALLOCATOR_TRACE=6 -DMULLE_OBJC_TRACE_LEAK=YES run <path>/<testname>.m
```

`MULLE_TESTALLOCATOR_TRACE=6` is bit 2 (block) plus bit 4 (stacktrace). Every
`alloced <addr>-<addr>` line is emitted together with its own stacktrace
inline, formatted as ` : [frame | frame | ...]`. The owner of the block is
therefore readable right at the allocation, no address matching required.

At the end of the run you will see the leak addresses (`### leak <addr>`).
Find the corresponding allocation in the vibecoding **stderr** log and read
its inline frame list:

``` bash
grep -n "alloced <leakaddress>" <path>/<testname>.tmp.stderr
```

IMPORTANT: The leak addresses will change with each `mulle-sde run`, so do not
memorize them.


## Correlating a leak address with its allocation

If you only have a leak address (or ran without the stacktrace bit), correlate
it manually. The `### leak` line is printed at the very end, while the matching
`alloced <addr>` line sits wherever the allocation happened -- often thousands
of lines earlier. A small `grep -B3 -A1` window will *not* find it.

Redirect the run to a log, then:

``` bash
grep -n "### leak" <log>                 # the leaked addresses
grep -n "alloced <leakaddress>" <log>    # the matching allocation, far earlier
```

Then walk the call trace backwards from that `alloced` line to the owning
frame.


## Hints

If you do not notice any leaks anymore, maybe the test is just crashing
instead.
One leak can easily depend on another leak. Find the highest level object
leak first. E.g. UIView before CALayer, UIWindow before UIView, UIApplication
before UIWindow and so forth.

In mulle-objc there is always an implicit NSAutoreleasePool in every thread
even in the main thread. So there is no need for `@autoreleasepool` in the
`main()` function.

Also check out the **testing** HOWTO for **valgrind** information.

Do not assume Apple semantics. For example check, which kinds of @properties
are automatically cleared on `-finalize` and which not. Look for a HOWTO
explaining **memory** management.
