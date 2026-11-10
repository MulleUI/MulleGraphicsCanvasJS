//
//  mulle-js-canvas-private.h
//  MulleGraphicsJS
//
//  Copyright (c) 2026 Nat! - Mulle kybernetiK.
//  All rights reserved.
//
//
//  Redistribution and use in source and binary forms, with or without
//  modification, are permitted provided that the following conditions are met:
//
//  Redistributions of source code must retain the above copyright notice, this
//  list of conditions and the following disclaimer.
//
//  Redistributions in binary form must reproduce the above copyright notice,
//  this list of conditions and the following disclaimer in the documentation
//  and/or other materials provided with the distribution.
//
//  Neither the name of Mulle kybernetiK nor the names of its contributors
//  may be used to endorse or promote products derived from this software
//  without specific prior written permission.
//
//  THIS SOFTWARE IS PROVIDED BY THE COPYRIGHT HOLDERS AND CONTRIBUTORS "AS IS"
//  AND ANY EXPRESS OR IMPLIED WARRANTIES, INCLUDING, BUT NOT LIMITED TO, THE
//  IMPLIED WARRANTIES OF MERCHANTABILITY AND FITNESS FOR A PARTICULAR PURPOSE
//  ARE DISCLAIMED. IN NO EVENT SHALL THE COPYRIGHT HOLDER OR CONTRIBUTORS BE
//  LIABLE FOR ANY DIRECT, INDIRECT, INCIDENTAL, SPECIAL, EXEMPLARY, OR
//  CONSEQUENTIAL DAMAGES (INCLUDING, BUT NOT LIMITED TO, PROCUREMENT OF
//  SUBSTITUTE GOODS OR SERVICES; LOSS OF USE, DATA, OR PROFITS; OR BUSINESS
//  INTERRUPTION) HOWEVER CAUSED AND ON ANY THEORY OF LIABILITY, WHETHER IN
//  CONTRACT, STRICT LIABILITY, OR TORT (INCLUDING NEGLIGENCE OR OTHERWISE)
//  ARISING IN ANY WAY OUT OF THE USE OF THIS SOFTWARE, EVEN IF ADVISED OF THE
//  POSSIBILITY OF SUCH DAMAGE.
//
#ifndef mulle_js_canvas_private_h__
#define mulle_js_canvas_private_h__

#include "include.h"

/*
 * The values handed to scripts. The mujs version pushed them onto a stack and
 * kept the payload in malloc'd userdata with a tag string and a finalizer;
 * these return the value instead, and the payload is the object's own
 * properties (see mulle-js-private.h for why).
 *
 * The context is the exception: its payload is the engine's opaque pointer,
 * which is exactly one pointer and belongs to the caller -- the layer that
 * draws. Nothing here frees it.
 */
MULLE_GRAPHICS_CANVAS_JS_GLOBAL
JSValue   mulle_js_push_CGContext( JSContext *ctx, void *pointer, float w, float h);

/*
 * Images are passed to the cg* functions inside this struct, which is what the
 * JavaScript object is read back into. The flags are used for repetition.
 */
struct mulle_js_cgimage
{
   int      handle;
   float    width;
   float    height;
   int      flags;
};

MULLE_GRAPHICS_CANVAS_JS_GLOBAL
JSValue   mulle_js_push_CGImage( JSContext *ctx, int handle, float w, float h, int flags);

// read a cgImage object back, returns 0 if the value is not one
MULLE_GRAPHICS_CANVAS_JS_GLOBAL
int   mulle_js_cgimage_of( JSContext *ctx, JSValue value, struct mulle_js_cgimage *p_image);

#include <mulle-color/CGColor.h>
MULLE_GRAPHICS_CANVAS_JS_GLOBAL
JSValue   mulle_js_push_CGColor( JSContext *ctx, CGColor color);

// read a cgColor object back, returns 0 if the value is not one
MULLE_GRAPHICS_CANVAS_JS_GLOBAL
int   mulle_js_cgcolor_of( JSContext *ctx, JSValue value, CGColor *p_color);

// ugliness...
MULLE_GRAPHICS_CANVAS_JS_GLOBAL
int   mulle_js_parse_repetition( char *s, int flags);

#endif
