# MulleGraphicsCanvasJS demo

Headless Canvas 2D demo. It creates a software GLES2 surface with
`mulle-aex-gl`, runs `canvas.js` through the `MulleJS` Canvas bridge and writes
the result to `canvas.png`.

``` sh
mulle-sde -d demo craft
mulle-sde -d demo run
```

`canvas.js` is found relative to the project directory, so run the command from
the `MulleGraphicsCanvasJS` root. Pass a different script path as the first
argument to `demo1` if needed.

The demo uses the `aex-gl` configuration because Canvas rendering needs a
backend. The library itself (`MulleGraphicsCanvasJS`) does not select one.
