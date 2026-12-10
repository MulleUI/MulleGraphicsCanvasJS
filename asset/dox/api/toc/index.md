# MulleGraphicsCanvasJS Library Documentation for AI
<!-- Keywords: canvas, javascript, bridge, objective-c, graphics, 2d, mquickjs -->

## 1. Introduction & Purpose

**MulleGraphicsCanvasJS** is the JavaScript binding for the MulleGraphics
**Canvas 2D** API. It installs a set of JavaScript globals and prototype
methods on top of a `JSContext` so that a script can draw through a native
`MulleGraphicsCanvas` object exactly the way a browser script draws through an
`HTMLCanvasElement`'s 2D context.

It solves the problem of scripting Canvas rendering from JavaScript: a host
creates a `CGContext`, wraps it in a `MulleJS` interpreter, and exposes the
context to the script. The script then calls the familiar Canvas 2D methods
(`beginPath`, `moveTo`, `fill`, `stroke`, `fillText`, gradients, images,
`getImageData`, shaders, ...) and reads/writes the familiar Canvas 2D
properties (`fillStyle`, `lineWidth`, `globalAlpha`, ...).

Key features at a high level:

- The whole Canvas 2D drawing surface (`ctx.*`) is available from JavaScript.
- A `Path2D` constructor and object with the Canvas 2D path methods.
- Gradient/paint objects (`createLinearGradient`, `createRadialGradient`,
  `cgBoxGradient`, `createPattern`, `cgImagePattern`) with `addColorStop`.
- Color helpers (`cgRGBf`, `cgRGBAf`, `cgHSL`, `cgLerpRGBA`,
  `CGColorMakeWithUTF8String`) and a sandbox.
- A "`cg*`" global function family that operates on a context passed as an
  explicit first argument, mirroring the native C drawing entry points.
- Host callbacks `loadImage()` and `loadFont()`, plus the `$( key)` accessor
  that turns host-registered Objective-C values into JavaScript values.

The library owns the `MulleJS( Canvas)` and `MulleJS( MulleUI)` categories and
the `mulle-js-canvas` C bridge. Generic JavaScript helpers such as
`MulleJS( Math)` and `MulleJS( Layout)` stay in `MulleGraphicsJS`. It is a
component of the `MulleUI` family and depends on `MulleGraphicsCanvas` (the
native Canvas and paint/path classes) and `MulleGraphicsJS` (the `MulleJS`
interpreter and its private bridge helpers).

## 2. Key Concepts & Design Philosophy

1. **The bridge is a set of categories plus C init functions, not a class.**
   `MulleJS( MulleUI)` and `MulleJS( Canvas)` are categories on the
   `MulleJS` interpreter. `-[MulleJS init]` (in `MulleGraphicsJS`) collects the
   `includeJavaScript` implementations of all such categories and calls them
   after the Objective-C bridge is installed. This library's two categories
   register the globals and the context prototype.

2. **`includeJavaScript` is the extension point.** A category that adds
   JavaScript to the interpreter implements `- (void) includeJavaScript`.
   `MulleJS( Canvas)` calls `mulle_js_init_javascript_math()` and
   `mulle_js_init_cgcontext_canvas()`; `MulleJS( MulleUI)` registers the host
   callbacks and calls `mulle_js_init_cgcontext_global()`.

3. **Two initialization entry points.** `mulle_js_init_cgcontext_canvas( ctx)`
   installs the **prototype** methods (the `ctx.*` methods and accessors, the
   `Path2D` methods, the paint `addColorStop`, and the color/image prototypes).
   `mulle_js_init_cgcontext_global( ctx)` installs the **globals** (the `cg*`
   function family, color factories, `Path2D`, constants, `NULL`). The second
   is guarded by a `NULL` global so it only runs once per context.

4. **Objects are tagged JS objects with the payload in the object itself.**
   The mujs version pushed values onto a stack and kept payloads in malloc'd
   userdata with a finalizer. Here `mulle_js_push_*` returns a `JSValue`; the
   payload lives as the object's own properties (`width`, `handle`, `r`, ...)
   and the object carries a **tag** (`MULLE_JS_CANVAS_TAG_CONTEXT`,
   `_PAINT`, `_PATH`, `_COLOR`, `_IMAGE`) checked by `mulle_js_tag_of_object`.

5. **The context is the exception.** A Canvas context object's opaque payload is
   the engine's `MulleGraphicsCanvas *`, which belongs to the layer that draws;
   nothing here frees it. Images, colors, paints and paths are read back out of
   the JavaScript object into plain C structs (`struct mulle_js_cgimage`,
   `CGColor`, `struct mulle_js_paint`) before use.

6. **Canvas state is mirrored in JavaScript.** The context carries a hidden
   `__mulleCanvasState` object (the current property values) and a
   `__mulleCanvasStateStack` array (for `save`/`restore`). Getters read the
   JavaScript state; setters call the native setter and update the state. This
   keeps `ctx.fillStyle` readable even though the native object may not expose a
   getter.

7. **`ctx` and `cgContext` are the same context.** The host registers the
   context under a key; `-[MulleJS jsValueForValue:forKey:]` recognizes both
   `"ctx"` and `"cgContext"` and wraps the pointer as a Canvas context object.
   The key `"background"` is likewise special-cased into a global color.

8. **Two drawing dialects.** Instance methods on the context (`ctx.fill()`) and
   globals that take the context first (`cgFill( ctx)`) both end up calling the
   same native `MulleGraphicsCanvas` method. The `cg*` family exists for the
   code path that has the context as an argument.

9. **Unsupported Canvas 2D features degrade gracefully.** `evenodd` fill/clip
   rules throw a `TypeError` ("evenodd ... is not supported"). `isContextLost`
   always returns false. `getContextAttributes` returns a fixed attribute set.

10. **The sandbox is opt-in and coarse.** `-[MulleJS enableSandboxWithRootUTF8String:]`
    (inherited category) wraps the Objective-C send hook so that only a fixed
    allow-list of `MulleGraphicsCanvas` selectors can be sent, denies all class
    lookups, and restricts `loadImage`/`loadFont` file reads to a root directory.

## 3. Core API & Data Structures

All signatures below are copied verbatim from the public headers. The private
header `mulle-js-canvas-private.h` is **not** part of the consumer API and is
described only as an internal note.

### 3.1. `MulleGraphicsCanvasJS.h` — the umbrella header

Include this as `<MulleGraphicsCanvasJS/MulleGraphicsCanvasJS.h>`. It imports
`import.h` (which pulls in the dependencies), defines the version, and pulls in
the generated `_MulleGraphicsCanvasJS-export.h` and
`_MulleGraphicsCanvasJS-provide.h`.

```objc
#define MULLE_GRAPHICS_CANVAS_JS_VERSION  ((0UL << 20) | (0 << 8) | 1)
```

The generated `_MulleGraphicsCanvasJS-export.h` re-exports the three public
category/dependency headers; `_MulleGraphicsCanvasJS-provide.h` includes the
public C header `mulle-js-canvas.h`.

### 3.2. `mulle-js-canvas.h` — the C bridge initialization

The public C surface. Two functions, both taking a `JSContext *`:

```c
MULLE_GRAPHICS_CANVAS_JS_GLOBAL
void  mulle_js_init_cgcontext_canvas( JSContext *ctx);
MULLE_GRAPHICS_CANVAS_JS_GLOBAL
void  mulle_js_init_cgcontext_global( JSContext *ctx);
```

- `mulle_js_init_cgcontext_canvas( ctx)` — installs the Canvas context
  **prototype** methods and property accessors, the `Path2D` prototype methods,
  the paint `addColorStop` method, and creates the color/image prototypes. Call
  once per context, after it is created.
- `mulle_js_init_cgcontext_global( ctx)` — installs the global function table
  (the `cg*` family, color factories, `Path2D`, `cgDegToRad`/`cgRadToDeg`), the
  global numeric constants, and `NULL`. It returns immediately if a `NULL`
  global already exists, so it is idempotent per context.

The symbol-visibility macro `MULLE_GRAPHICS_CANVAS_JS_GLOBAL` is defined by
`generic/include.h` / `generic/import.h` (`MULLE_C_GLOBAL`, or `extern` in a
consumer).

### 3.3. `MulleJS+Canvas.h` — the `MulleJS( Canvas)` category

```objc
@interface MulleJS( Canvas)
@end
```

The header declares no methods; the category is empty in the header and
implements `- (void) includeJavaScript` in `MulleJS+Canvas.m`. That
implementation calls `mulle_js_init_javascript_math( self->_state)` (from
`MulleGraphicsJS`) and `mulle_js_init_cgcontext_canvas( self->_state)`.

### 3.4. `MulleJS+MulleUI.h` — the `MulleJS( MulleUI)` category

```objc
@interface MulleJS( MulleUI)

- (JSValue) jsValueForValue:(id) value
                     forKey:(NSString *) key;

- (BOOL) enableSandboxWithRootUTF8String:(char *) root;
@end
```

- `- (JSValue) jsValueForValue:(id) value forKey:(NSString *) key;` — converts a
  host object (`value`, the result of `-[MulleJS objectForKey:]`) into a
  JavaScript value. The key selects the conversion:
  - `"ctx"` / `"cgContext"` → a Canvas context object built from
    `[value pointerValue]` and the `"width"`/`"height"` keys
    (`mulle_js_push_CGContext`).
  - `"background"` → a color object (`mulle_js_push_CGColor`), also published as
    the global `background`.
  - anything else → a generic `id` userdata wrapping the object pointer.
- `- (BOOL) enableSandboxWithRootUTF8String:(char *) root;` — restricts scripts
  to the documented app selectors and to files below `root`. Pass `NULL` to use
  the current working directory. Returns `NO` when the root cannot be resolved
  or the Objective-C bridge is unavailable. On success it wraps the send hook,
  denies class lookup, and removes the `objc`, `objc_call`, `objc_get_class`,
  `objc_register_selector`, and `objc_add_method` globals. Idempotent (returns
  `YES` if already sandboxed).

The category's `- (void) includeJavaScript` registers three globals and the
global function table:

```c
mulle_js_define_global_function( ctx, MulleJS_loadImage, "loadImage", 1);
mulle_js_define_global_function( ctx, MulleJS_loadFont, "loadFont", 1);
mulle_js_define_global_function( ctx, MulleJS_objectForKey, "$", 1);

mulle_js_init_cgcontext_global( ctx);
```

### 3.5. `MulleObjCDeps+MulleGraphicsCanvasJS.h` — loader dependency declaration

Public because other libraries that depend on this one declare their load in
their `MulleObjcLoader` class through it. Guarded by `#ifdef __MULLE_OBJC__`.

```objc
@interface MulleObjCDeps( MulleGraphicsCanvasJS)

+ (struct _mulle_objc_dependency *) dependencies;

@end
```

`+dependencies` returns a static array generated from `objc-deps.inc` (built by
the mulle-objc developer tool set) and terminated by
`{ MULLE_OBJC_NO_CLASSID, MULLE_OBJC_NO_CATEGORYID }`.

### 3.6. Internal note: `mulle-js-canvas-private.h`

Private header (`MULLE_GRAPHICS_CANVAS_JS_GLOBAL`-declared helpers used by the
bridge and by `MulleGraphicsJS`; **not** public API, do not include from
application code):

```c
JSValue   mulle_js_push_CGContext( JSContext *ctx, void *pointer, float w, float h);

struct mulle_js_cgimage
{
   int      handle;
   float    width;
   float    height;
   int      flags;
};

JSValue   mulle_js_push_CGImage( JSContext *ctx, int handle, float w, float h, int flags);
int       mulle_js_cgimage_of( JSContext *ctx, JSValue value, struct mulle_js_cgimage *p_image);
JSValue   mulle_js_push_CGColor( JSContext *ctx, CGColor color);
int       mulle_js_cgcolor_of( JSContext *ctx, JSValue value, CGColor *p_color);
int       mulle_js_parse_repetition( char *s, int flags);
```

`mulle_js_cgimage_of` / `mulle_js_cgcolor_of` return 0 when the value is not a
tagged image/color object. `mulle_js_parse_repetition` maps `"repeat"`,
`"repeat-x"`, `"repeat-y"`, and `"no-repeat"` to `CGImageFlag*` values.

### 3.7. JavaScript API — context methods (installed by `mulle_js_init_cgcontext_canvas`)

The Canvas context object is what `ctx`/`cgContext` becomes. The methods below
are exactly the entries of `CGContext_function_table` (name → native intent):

- **Paths / shapes:** `beginPath`, `closePath`, `moveTo`, `lineTo`,
  `quadraticCurveTo`, `bezierCurveTo`, `arc`, `arcTo`, `ellipse`, `rect`,
  `roundRect`, `clip`, `resetClip`, `fill`, `stroke`, `fillRect`,
  `strokeRect`, `clearRect`.
- **Hit testing:** `isPointInPath`, `isPointInStroke`.
- **Transforms:** `save`, `restore`, `reset`, `getTransform`, `setTransform`,
  `resetTransform`, `transform`, `translate`, `rotate`, `scale`.
- **Text:** `fillText`, `text`, `textBox`, `measureText` (returns
  `{ width }`).
- **Images / pixels:** `drawImage`, `getImageData` (returns
  `{ width, height, data }` with a `Uint8ClampedArray`), `createImageData`,
  `putImageData`.
- **Paints / layers:** `createLinearGradient`, `createRadialGradient`,
  `createPattern`, `createLayer`, `setTarget`, `applyShader`, `composite`.
- **Misc:** `getContextAttributes`, `isContextLost` (always false).

Some native operations are **not** context methods; they exist only as `cg*`
globals (section 3.11) or as property accessors: `scissor`,
`intersectScissor`, `resetScissor`, `roundRectVarying`, `skewX`, `skewY`,
`circle`, `setupForEffectRender`, and the `set*` value setters
(`cgFillColor`, `cgStrokeWidth`, `cgFontFace`, ...). Setting a tracked property
is done through the accessor (`ctx.lineWidth = 5`), not a `ctx.setLineWidth()`.

**Property accessors** (getter/setter pairs, tracked in `__mulleCanvasState`):
`fillStyle`, `font`, `globalAlpha`, `globalCompositeOperation`, `lineCap`,
`lineJoin`, `lineWidth`, `miterLimit`, `strokeStyle`, `textAlign`,
`textBaseline`, `letterSpacing`. Defaults: `fillStyle`/`strokeStyle`
`"#000000"`, `font` `"10px sans"`, `globalAlpha` `1.0`,
`globalCompositeOperation` `"source-over"`, `lineCap` `"butt"`, `lineJoin`
`"miter"`, `lineWidth` `1.0`, `miterLimit` `10.0`, `textAlign` `"start"`,
`textBaseline` `"alphabetic"`, `letterSpacing` `0.0`.

### 3.8. JavaScript API — `Path2D`

`Path2D` is a global function evaluated from
`"(function( arg) { return( __Path2D_create( arg)); })"`. `__Path2D_create`
accepts either another `Path2D` (copied), an SVG path string
(`MulleGraphicsCanvasPath pathWithSVGString:`), or nothing. Its methods:
`moveTo`, `lineTo`, `quadraticCurveTo`, `bezierCurveTo`, `arcTo`, `rect`,
`arc`, `ellipse`, `roundRect`, `closePath`, `addPath`. `addPath` accepts an
optional transform given either as six numbers `(a, b, c, d, e, f)` or as an
object with those properties.

### 3.9. JavaScript API — paint / gradient objects

Paint objects are returned by `createLinearGradient`, `createRadialGradient`,
`cgBoxGradient`, `cgLinearGradient`, `cgRadialGradient`, `createPattern`, and
`cgImagePattern`. They carry the descriptor fields
(`type`, `startX/Y`, `endX/Y`, `rectX/Y/W/H`, `cornerRadius`, `feather`,
`innerRadius`, inner/outer RGBA, `image`, `angle`, `alpha`) as JavaScript
numbers, plus the gradient stops in a hidden `__mulleCanvasStops` flat array
(five numbers per stop). Their one method is `addColorStop( offset, style)`.
Assigning a paint to `ctx.fillStyle` / `ctx.strokeStyle` routes it through
`MulleGraphicsCanvasPaint`.

### 3.10. JavaScript API — color objects and factories

Color objects carry `r`, `g`, `b`, `a` as numbers (tag
`MULLE_JS_CANVAS_TAG_COLOR`). Globals:

- `cgRGBf( r, g, b)`, `cgRGBAf( r, g, b, a)`, `cgHSL( h, s, l)`,
  `cgLerpRGBA( color1, color2, t)`, `CGColorMakeWithUTF8String( s)`.
- `cgDegToRad( deg)`, `cgRadToDeg( rad)`.
- `NULL` is defined as the number `0`.

### 3.11. JavaScript API — the `cg*` global function family

Each takes the context as its first argument (or is called with `this` bound to
a context), followed by the same arguments as the context method:

`cgArc`, `cgArcTo`, `cgBeginPath`, `cgBezierTo`, `cgBoxGradient`, `cgCircle`,
`cgClosePath`, `cgEllipse`, `cgFill`, `cgGetImageData`, `cgPutImageData`,
`cgImagePattern`, `cgIntersectScissor`, `cgLinearGradient`, `cgLineTo`,
`cgMoveTo`, `cgQuadTo`, `cgRadialGradient`, `cgRect`, `cgResetScissor`,
`cgResetTransform`, `cgRestore`, `cgRotate`, `cgRoundedRect`,
`cgRoundedRectVarying`, `cgSave`, `cgScale`, `cgScissor`,
`cgSetupForEffectRender`, `cgBezierTessellation`, `cgFillColor`, `cgFillPaint`,
`cgFontBlur`, `cgFontFace`, `cgFontFaceId`, `cgFontSize`, `cgGlobalAlpha`,
`cgGlobalCompositeBlendFunc`, `cgGlobalCompositeBlendFuncSeparate`,
`cgGlobalCompositeOperation`, `cgLineCap`, `cgMiterLimit`, `cgPathWinding`,
`cgShapeAntiAlias`, `cgStrokeColor`, `cgStrokePaint`, `cgStrokeWidth`,
`setTextAlign`, `cgTextColor`, `cgTextLetterSpacing`, `cgTextLineHeight`,
`cgSkewX`, `cgSkewY`, `cgStroke`, `cgText`, `cgTextBox`, `cgTransform`,
`cgTranslate`.

### 3.12. JavaScript API — numeric constants

Installed as global numbers:

- `CARotationDirectionCounterClockWise`, `CARotationDirectionClockWise`
- `CGPathFillStyleSolid`, `CGPathFillStyleHole`
- `CGLineCapButt`, `CGLineCapRound`, `CGLineCapSquare`, `CGLineCapBevel`,
  `CGLineCapMiter`
- `CGTextAlignLeft`, `CGTextAlignCenter`, `CGTextAlignRight`, `CGTextAlignTop`,
  `CGTextAlignMiddle`, `CGTextAlignBottom`, `CGTextAlignBaseline`
- `CGBlendFactorZero`, `CGBlendFactorOne`, `CGBlendFactorSrcColor`,
  `CGBlendFactorOneMinusSrcColor`, `CGBlendFactorDstColor`,
  `CGBlendFactorOneMinusDstColor`, `CGBlendFactorSrcAlpha`,
  `CGBlendFactorOneMinusSrcAlpha`, `CGBlendFactorDstAlpha`,
  `CGBlendFactorOneMinusDstAlpha`, `CGBlendFactorSrcAlphaSaturate`
- `CGCompositeOperationSourceOver`, `CGCompositeOperationSourceIn`,
  `CGCompositeOperationSourceOut`, `CGCompositeOperationAtop`,
  `CGCompositeOperationDestinationOver`, `CGCompositeOperationDestinationIn`,
  `CGCompositeOperationDestinationOut`, `CGCompositeOperationDestinationAtop`,
  `CGCompositeOperationLighter`, `CGCompositeOperationCopy`,
  `CGCompositeOperationXOR`

### 3.13. JavaScript API — host callbacks and `$`

- `$( key)` — returns the host object registered under `key` as a JavaScript
  value (see `jsValueForValue:forKey:`). Returns `undefined` for an unknown key.
- `loadImage( name [, repetition])` — looks `name` up in the host object store
  (or reads it as a file through `CGImage`), remembers it under its path, and
  returns a tagged image object (`{ handle, width, height, flags }`). Returns
  `undefined` on failure. File access is checked against the sandbox root.
- `loadFont( fontpath [, name])` — reads the font file through the layout
  context's font function table and remembers it under `name` (defaults to the
  path). Returns the name to use in `ctx.font = "48px <name>"`, or `undefined`.

## 4. Performance Characteristics

- **Initialization:** `O(number of globals + prototype methods)`, done once per
  context. `mulle_js_init_cgcontext_global` is idempotent (guarded by the
  `NULL` global) so a repeated call is `O(1)`.
- **Method dispatch:** each `ctx.method(...)` is a tagged-object lookup
  (`mulle_js_tag_of_object`) plus a property read; no reflection over the
  Objective-C runtime. `cg*` globals are the same but take the context as an
  argument, with the argument list shifted by one (`CGContext_arguments`).
- **Images:** `loadImage` caches decoded images in the host object store keyed by
  path (and repeats the decode only when the requested repetition flags differ),
  so calling it every frame is a lookup, not a decode. `loadFont` likewise
  remembers the font in the layout context's font map.
- **Pixel access:** `getImageData` copies the framebuffer rectangle row by row
  into a fresh `Uint8ClampedArray` (`O(w*h*4)`); `putImageData` copies the
  array back element by element (`O(w*h*4)`, allocating one byte buffer).
  `drawImage` and shader application go through the native texture path.
- **State:** `save`/`restore` snapshot the twelve tracked properties into a
  JavaScript object pushed on a JavaScript array; both are `O(1)` in the number
  of properties.
- **Thread safety:** not thread-safe. Everything runs on the single thread that
  owns the `JSContext`; the underlying `MulleGraphicsCanvas` is also
  single-context. Do not draw from multiple threads.

## 5. AI Usage Recommendations & Patterns

**Best practices**

1. Create the interpreter with the mulle-objc factory (`[MulleJS instance]`),
   never `-alloc`/`-new`, and register the context before running a script.
2. Register the context under `"ctx"` **and** `"cgContext"` (both are
   recognized), and register `"CGContext"`, `"width"`, and `"height"` as the
   bridge expects (`loadImage` reads `[self objectForKey:@"CGContext"]`).
3. Set a background (or a global `background` color) before drawing, or call
   `clearRect`, so the frame is not left undefined.
4. Let the library register its globals by relying on `-[MulleJS init]`; do not
   call `mulle_js_init_cgcontext_canvas`/`_global` yourself unless you build a
   bare `JSContext`.
5. Use `Path2D` + `ctx.fill( path)` / `ctx.stroke( path)` when a path must be
   reused or transformed; use `ctx.beginPath()` for one-shot paths.
6. Use `ctx.save()` / `ctx.restore()` around transform/state changes; `reset`
   clears the whole state and the saved stack.

**Common pitfalls**

1. `evenodd` fill and clip rules throw a `TypeError` — only `nonzero` (and the
   default) is supported.
2. A color or image passed where a paint is expected (or vice versa) is ignored
   (returns `undefined`); check the object type, not just truthiness.
3. `createLayer`/`applyShader`/`composite` require the framebuffer to belong to
   the same `CGContext` as the canvas; a foreign image is silently rejected.
4. `ctx.font` is a string in the form `"<size>px <name>"`; a font loaded with
   `loadFont` must be selected by the **name returned** by `loadFont`.
5. `enableSandboxWithRootUTF8String:` denies class lookups and removes the
   `objc*` globals; scripts that relied on them stop working.
6. `measureText` returns an object with a `width` property only (no
   `actualBoundingBox*` metrics).
7. `isContextLost` always returns `false`; do not build a context-loss recovery
   path around it.
8. `getImageData` returns a fresh array each call; do not assume identity or
   caching.

**Idiomatic usage**

```objc
MulleJS   *js;

js = [MulleJS instance];                    /* factory, not alloc/init */
[js setObject:[NSValue valueWithPointer:context]
        forKey:@"ctx"];
[js setObject:[NSValue valueWithPointer:context]
        forKey:@"cgContext"];
[js setObject:context
        forKey:@"CGContext"];
[js setObject:@(width)
        forKey:@"width"];
[js setObject:@(height)
        forKey:@"height"];
[js runScriptFileUTF8String:"canvas.js"];   /* returns BOOL */
```

```js
/* Inside the script: */
var ctx = $('cgContext');

ctx.fillStyle = "red";
ctx.beginPath();
ctx.arc( 100, 100, 50, 0, Math.PI * 2, false);
ctx.fill();
```

## 6. Integration Examples

### Example 1: Draw a frame with the Canvas 2D context

```objc
#import <MulleGraphicsCanvasJS/MulleGraphicsCanvasJS.h>

#include <stdio.h>


static int   draw( MulleJS *js)
{
   char   *script;

   script = "var ctx = $('cgContext');\n"
            "ctx.fillStyle = 'blue';\n"
            "ctx.beginPath();\n"
            "ctx.arc( 75, 75, 50, 0, Math.PI * 2, false);\n"
            "ctx.fill();\n";

   return( [js runScriptUTF8String:script] ? 0 : 1);
}
```

### Example 2: Register a context and run a script file

```objc
#import <MulleGraphicsCanvasJS/MulleGraphicsCanvasJS.h>

#include <stdio.h>


int   runScript( MulleJS *js, CGContext *context,
                 NSUInteger width, NSUInteger height)
{
   [js setObject:[NSValue valueWithPointer:context]
           forKey:@"ctx"];
   [js setObject:[NSValue valueWithPointer:context]
           forKey:@"cgContext"];
   [js setObject:context
           forKey:@"CGContext"];
   [js setObject:@(width)
           forKey:@"width"];
   [js setObject:@(height)
           forKey:@"height"];

   if( ! [js runScriptFileUTF8String:"canvas.js"])
   {
      mulle_printf( "the script failed\n");
      return( 1);
   }
   return( 0);
}
```

### Example 3: Use a reusable `Path2D` and a gradient

```js
var ctx = $('cgContext');

var path = new Path2D();
path.rect( 10, 10, 100, 100);

var gradient = ctx.createLinearGradient( 0, 0, 0, 100);
gradient.addColorStop( 0, 'white');
gradient.addColorStop( 1, 'black');

ctx.fillStyle = gradient;
ctx.fill( path);
```

### Example 4: Enable the sandbox before running untrusted script

```objc
#import <MulleGraphicsCanvasJS/MulleGraphicsCanvasJS.h>

#include <stdio.h>


int   runUntrusted( MulleJS *js)
{
   if( ! [js enableSandboxWithRootUTF8String:"/tmp/opencode/assets"])
   {
      mulle_printf( "could not enable the sandbox\n");
      return( 1);
   }
   return( [js runScriptFileUTF8String:"canvas.js"] ? 0 : 1);
}
```

## 7. Dependencies

Direct `mulle-sde` dependencies (from `.mulle/etc/sourcetree/config`):

- **MulleGraphicsCanvas** — the native Canvas 2D implementation:
  `MulleGraphicsCanvas`, `MulleGraphicsCanvasPaint`,
  `MulleGraphicsCanvasPath`, and the underlying `CGContext`/`CGFramebuffer`/
  `CGImage`/`CGColor` types (through `MulleCG` and `mulle-color`). Marked
  `no-singlephase`.
- **MulleGraphicsJS** — the `MulleJS` interpreter and its private JavaScript
  bridge helpers (`mulle-js-private.h`, `mulle-js-math.h`) used to define
  globals, tag objects, and read arguments. Marked `no-singlephase`.
- **mulle-objc-tools** — a build-time tool dependency
  (`no-all-load,no-bequeath,no-cmake-inherit,no-header,no-link`); it produces the
  mulle-objc runtime dependency information (`objc-deps.inc`). Not linked.

System includes used by the bridge sources: `<math.h>`, `<stdint.h>`,
`<stdio.h>`, `<stdlib.h>`, `<string.h>`, `<limits.h>`, `<unistd.h>`.

Transitive dependencies (used through the above, not declared directly):
`MulleFoundationBase` (the MulleObjC runtime and Foundation), the MicroQuickJS
engine (`mquickjs`, via `mulle-quickjs`), and the mulle-c libraries
(`mulle-c11`, `mulle-allocator`, `mulle-container`).
