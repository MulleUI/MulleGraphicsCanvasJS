//
//  mulle-js-canvas.m
//  MulleGraphicsCanvasJS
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
#define _GNU_SOURCE

#include <MulleGraphicsJS/mulle-js-private.h>
#include "mulle-js-canvas.h"
#include "mulle-js-canvas-private.h"

#include "include-private.h"

#import <MulleGraphicsCanvas/MulleGraphicsCanvas.h>
#import <MulleJS/MulleJS.h>
#import <MulleGraphicsCanvas/MulleGraphicsCanvasPaint.h>
#import <MulleCG/CGContext+CGFramebuffer.h>
#import <MulleCG/CGContext+Drawing.h>
#import <MulleCG/CGContext+ImageEffect.h>
#import <MulleCG/CGContext+Render.h>
#import <MulleCG/CGContext+Shader.h>
#import <MulleCG/CGContext+UIGraphicsDrawing.h>
#import <MulleCG/CGFramebuffer.h>
#import <MulleCG/CGImage.h>
#import <mulle-color/CGColor.h>
#import <mulle-color/CGColorNames.h>

#include <math.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>


#define MULLE_JS_CANVAS_STATE_KEY   "__mulleCanvasState"
#define MULLE_JS_CANVAS_STACK_KEY   "__mulleCanvasStateStack"
#define MULLE_JS_CANVAS_STOPS_KEY   "__mulleCanvasStops"


enum
{
   MULLE_JS_PAINT_LINEAR_GRADIENT,
   MULLE_JS_PAINT_RADIAL_GRADIENT,
   MULLE_JS_PAINT_BOX_GRADIENT,
   MULLE_JS_PAINT_IMAGE_PATTERN
};

struct mulle_js_paint
{
   int       type;
   CGPoint   start;
   CGPoint   end;
   CGRect    rect;
   CGFloat   cornerRadius;
   CGFloat   feather;
   CGFloat   innerRadius;
   CGColor   innerColor;
   CGColor   outerColor;
   int       image;
   float     angle;
   float     alpha;
};


static MulleGraphicsCanvas   *mulle_js_canvas_of( JSContext *ctx, JSValue value)
{
   if( mulle_js_tag_of_object( ctx, value) != MULLE_JS_CANVAS_TAG_CONTEXT)
      return( NULL);
   return( JS_GetOpaque( ctx, value));
}


static int   CGContext_arguments( JSContext *ctx,
                                  JSValue *this_val,
                                  int argc,
                                  JSValue *argv,
                                  MulleGraphicsCanvas **p_canvas,
                                  JSValue **p_args)
{
   MulleGraphicsCanvas   *canvas;

   canvas = mulle_js_canvas_of( ctx, *this_val);
   if( canvas)
   {
      *p_canvas = canvas;
      *p_args   = argv;
      return( argc);
   }

   if( argc > 0)
   {
      canvas = mulle_js_canvas_of( ctx, argv[ 0]);
      if( canvas)
      {
         *p_canvas = canvas;
         *p_args   = &argv[ 1];
         return( argc - 1);
      }
   }

   *p_canvas = NULL;
   *p_args   = argv;
   return( argc);
}


static MulleGraphicsCanvas   *CGContext_of_property( JSContext *ctx, JSValue *this_val)
{
   return( mulle_js_canvas_of( ctx, *this_val));
}


static JSValue   CGContext_object_of( JSContext *ctx,
                                      JSValue *this_val,
                                      int argc,
                                      JSValue *argv)
{
   if( mulle_js_canvas_of( ctx, *this_val))
      return( *this_val);
   if( argc > 0 && mulle_js_canvas_of( ctx, argv[ 0]))
      return( argv[ 0]);
   return( JS_UNDEFINED);
}


static JSValue   CGContext_state_get( JSContext *ctx,
                                      JSValue object,
                                      char *key);
static double    CGContext_state_get_number( JSContext *ctx,
                                             JSValue object,
                                             char *key,
                                             double fallback);
static JSValue   CGContext_state_get_string( JSContext *ctx,
                                             JSValue object,
                                             char *key,
                                             char *fallback);
static JSValue   CGContext_state_get_value( JSContext *ctx,
                                            JSValue object,
                                            char *key,
                                            char *fallback);
static void      CGContext_state_set( JSContext *ctx,
                                      JSValue object,
                                      char *key,
                                      JSValue value);
static void      CGContext_state_set_number( JSContext *ctx,
                                             JSValue object,
                                             char *key,
                                             double value);
static void      CGContext_state_set_string( JSContext *ctx,
                                             JSValue object,
                                             char *key,
                                             char *value);
static void      CGContext_state_init( JSContext *ctx, JSValue object);
static void      CGContext_state_apply( JSContext *ctx, JSValue object);
static void      CGContext_state_save( JSContext *ctx, JSValue object);
static void      CGContext_state_restore( JSContext *ctx, JSValue object);
static void      CGContext_state_reset( JSContext *ctx, JSValue object);


static CGFramebuffer   *CGContext_framebuffer_of_value( JSContext *ctx, JSValue value)
{
   id   image;

   if( mulle_js_tag_of_object( ctx, value) != MULLE_JS_CANVAS_TAG_IMAGE)
      return( NULL);

   image = JS_GetOpaque( ctx, value);
   if( ! image || ![image isKindOfClass:[CGFramebuffer class]])
      return( NULL);
   return( (CGFramebuffer *) image);
}


static void   CGContext_setCanvasSize( JSContext *ctx,
                                       JSValue object,
                                       CGFloat width,
                                       CGFloat height)
{
   JSGCRef   canvas_ref;

   mulle_js_set_number_property( ctx, object, "width", width);
   mulle_js_set_number_property( ctx, object, "height", height);

   JS_AddGCRef( ctx, &canvas_ref);
   canvas_ref.val = JS_GetPropertyStr( ctx, object, "canvas");
   if( ! JS_IsException( canvas_ref.val) && ! JS_IsUndefined( canvas_ref.val))
   {
      mulle_js_set_number_property( ctx, canvas_ref.val, "width", width);
      mulle_js_set_number_property( ctx, canvas_ref.val, "height", height);
   }
   JS_DeleteGCRef( ctx, &canvas_ref);
}


static JSValue   CGContext_objectKeys( JSContext *ctx, JSValue object)
{
   JSValue   keys;
   JSValue   objectClass;

   objectClass = mulle_js_lookup_global( ctx, "Object");
   if( JS_IsException( objectClass) || JS_IsUndefined( objectClass))
      return( JS_EXCEPTION);

   keys = JS_GetPropertyStr( ctx, objectClass, "keys");
   if( JS_IsException( keys) || JS_IsUndefined( keys))
      return( JS_EXCEPTION);

   return( mulle_js_call2( ctx, keys, objectClass, object, JS_UNDEFINED));
}


static double   CGContext_numberAtIndex( JSContext *ctx, JSValue object, uint32_t index)
{
   JSValue   value;
   double    result;

   value  = JS_GetPropertyUint32( ctx, object, index);
   result = 0.0;
   if( JS_IsException( value) || JS_IsUndefined( value) || JS_IsNull( value))
      return( 0.0);
   if( JS_ToNumber( ctx, &result, value))
      return( 0.0);
   return( result);
}


static int   CGContext_setUniformName( struct CGUniform *uniform, const char *name)
{
   size_t   length;

   length = strlen( name);
   uniform->name = malloc( length + 1);
   if( ! uniform->name)
      return( 0);

   memcpy( uniform->name, name, length + 1);
   return( 1);
}


static int   CGContext_setSamplerUniform( JSContext *ctx,
                                           JSValue value,
                                           struct CGUniform *uniform)
{
   JSCStringBuf             buf;
   const char               *filter;
   JSValue                  filterValue;
   int                      flags;
   struct mulle_js_cgimage  image;
   JSValue                  imageValue;
   size_t                   length;
   const char               *wrap;
   JSValue                  wrapValue;

   if( mulle_js_cgimage_of( ctx, value, &image))
   {
      uniform->type                 = CGUniformTypeSampler;
      uniform->sampler.textureID    = (CGTextureID) image.handle;
      uniform->sampler.textureFlags = (NSUInteger) image.flags;
      return( 1);
   }

   imageValue = JS_GetPropertyStr( ctx, value, "image");
   if( JS_IsException( imageValue) || JS_IsUndefined( imageValue) || JS_IsNull( imageValue))
      return( 0);

   if( ! mulle_js_cgimage_of( ctx, imageValue, &image))
      return( 0);

   flags = image.flags;

   filterValue = JS_GetPropertyStr( ctx, value, "filter");
   if( ! JS_IsException( filterValue) && ! JS_IsUndefined( filterValue) && ! JS_IsNull( filterValue))
   {
      filter = JS_ToCStringLen( ctx, &length, filterValue, &buf);
      if( filter)
      {
         if( ! strcmp( filter, "nearest"))
            flags |= CGImageFlagNearest;
         else
            if( ! strcmp( filter, "linear"))
               flags &= ~CGImageFlagNearest;
      }
   }

   wrapValue = JS_GetPropertyStr( ctx, value, "wrap");
   if( ! JS_IsException( wrapValue) && ! JS_IsUndefined( wrapValue) && ! JS_IsNull( wrapValue))
   {
      wrap = JS_ToCStringLen( ctx, &length, wrapValue, &buf);
      if( wrap)
      {
         if( ! strcmp( wrap, "repeat"))
            flags |= CGImageFlagRepeatX | CGImageFlagRepeatY;
         else
            if( ! strcmp( wrap, "repeat-x"))
               flags |= CGImageFlagRepeatX;
            else
               if( ! strcmp( wrap, "repeat-y"))
                  flags |= CGImageFlagRepeatY;
               else
                  if( ! strcmp( wrap, "clamp") || ! strcmp( wrap, "no-repeat"))
                     flags &= ~(CGImageFlagRepeatX | CGImageFlagRepeatY);
      }
   }

   uniform->type                 = CGUniformTypeSampler;
   uniform->sampler.textureID    = (CGTextureID) image.handle;
   uniform->sampler.textureFlags = (NSUInteger) flags;
   return( 1);
}


static NSUInteger   CGContext_collectUniforms( JSContext *ctx,
                                               JSValue object,
                                               NSUInteger width,
                                               NSUInteger height,
                                               struct CGUniform **p_uniforms)
{
   JSValue             key;
   JSValue             value;
   JSGCRef             keys_ref;
   JSCStringBuf        buf;
   const char         *name;
   struct CGUniform   *uniforms;
   size_t              name_length;
   NSUInteger          count;
   NSUInteger          actual;
   NSUInteger          i;
   double              length;
   double              number;
   int                 elements;
   int                 has_dimensions;
   int                 has_input_clamp;
   int                 has_input_size;
   int                 has_keys;
   int                 j;

   *p_uniforms = NULL;

   count    = 0;
   has_keys = 0;

   if( ! JS_IsUndefined( object) && ! JS_IsNull( object) && ! JS_IsException( object))
   {
      JS_AddGCRef( ctx, &keys_ref);
      has_keys = 1;
      keys_ref.val = CGContext_objectKeys( ctx, object);
      if( ! JS_IsException( keys_ref.val) && ! JS_IsUndefined( keys_ref.val))
      {
         length = mulle_js_number_property( ctx, keys_ref.val, "length");
         count  = length > 0.0 ? (NSUInteger) length : 0;
      }
      else
      {
         JS_DeleteGCRef( ctx, &keys_ref);
         has_keys = 0;
      }
   }

   uniforms = calloc( count + 3, sizeof( struct CGUniform));
   if( ! uniforms)
   {
      if( has_keys)
         JS_DeleteGCRef( ctx, &keys_ref);
      return( 0);
   }

   actual          = 0;
   has_dimensions  = 0;
   has_input_clamp = 0;
   has_input_size  = 0;

   for( i = 0; i < count; i++)
   {
      key  = JS_GetPropertyUint32( ctx, keys_ref.val, (uint32_t) i);
      name = JS_ToCStringLen( ctx, &name_length, key, &buf);
      if( ! name)
         continue;

      uniforms[ actual].name = malloc( name_length + 1);
      if( ! uniforms[ actual].name)
         continue;
      memcpy( uniforms[ actual].name, name, name_length);
      uniforms[ actual].name[ name_length] = 0;

      if( ! strcmp( uniforms[ actual].name, "uDimensions"))
         has_dimensions = 1;
      if( ! strcmp( uniforms[ actual].name, "uInputClamp"))
         has_input_clamp = 1;
      if( ! strcmp( uniforms[ actual].name, "uInputSize"))
         has_input_size = 1;

      value = JS_GetPropertyStr( ctx, object, uniforms[ actual].name);
      if( JS_IsArray( ctx, value))
      {
         elements = (int) mulle_js_number_property( ctx, value, "length");
         if( elements >= 4)
         {
            uniforms[ actual].type = CGUniformTypeVec4;
            for( j = 0; j < 4; j++)
               uniforms[ actual].vec4[ j] = (float) CGContext_numberAtIndex( ctx, value, (uint32_t) j);
         }
         else
            if( elements == 3)
            {
               uniforms[ actual].type = CGUniformTypeVec3;
               for( j = 0; j < 3; j++)
                  uniforms[ actual].vec3[ j] = (float) CGContext_numberAtIndex( ctx, value, (uint32_t) j);
            }
            else
               if( elements >= 2)
               {
                  uniforms[ actual].type = CGUniformTypeVec2;
                  for( j = 0; j < 2; j++)
                     uniforms[ actual].vec2[ j] = (float) CGContext_numberAtIndex( ctx, value, (uint32_t) j);
               }
               else
               {
                  uniforms[ actual].type       = CGUniformTypeFloat;
                  uniforms[ actual].floatValue = (float) CGContext_numberAtIndex( ctx, value, 0);
               }
      }
      else
      {
         if( ! CGContext_setSamplerUniform( ctx, value, &uniforms[ actual]))
         {
            number = 0.0;
            if( ! JS_ToNumber( ctx, &number, value))
            {
               uniforms[ actual].type       = CGUniformTypeFloat;
               uniforms[ actual].floatValue = (float) number;
            }
         }
      }
      actual++;
   }

   if( has_keys)
      JS_DeleteGCRef( ctx, &keys_ref);

   if( ! has_input_size)
   {
      if( CGContext_setUniformName( &uniforms[ actual], "uInputSize"))
      {
         uniforms[ actual].type     = CGUniformTypeVec4;
         uniforms[ actual].vec4[ 0] = (float) width;
         uniforms[ actual].vec4[ 1] = (float) height;
         uniforms[ actual].vec4[ 2] = 0.0f;
         uniforms[ actual].vec4[ 3] = 0.0f;
         actual++;
      }
   }

   if( ! has_input_clamp)
   {
      if( CGContext_setUniformName( &uniforms[ actual], "uInputClamp"))
      {
         uniforms[ actual].type     = CGUniformTypeVec4;
         uniforms[ actual].vec4[ 0] = 0.0f;
         uniforms[ actual].vec4[ 1] = 0.0f;
         uniforms[ actual].vec4[ 2] = 1.0f;
         uniforms[ actual].vec4[ 3] = 1.0f;
         actual++;
      }
   }

   if( ! has_dimensions)
   {
      if( CGContext_setUniformName( &uniforms[ actual], "uDimensions"))
      {
         uniforms[ actual].type     = CGUniformTypeVec2;
         uniforms[ actual].vec2[ 0] = (float) width;
         uniforms[ actual].vec2[ 1] = (float) height;
         actual++;
      }
   }

   *p_uniforms = uniforms;
   return( actual);
}


static void   CGContext_freeUniforms( struct CGUniform *uniforms, NSUInteger count)
{
   NSUInteger   i;

   if( ! uniforms)
      return;

   for( i = 0; i < count; i++)
      free( uniforms[ i].name);
   free( uniforms);
}


static void   mulle_js_paint_store( JSContext *ctx, JSValue object, struct mulle_js_paint *paint)
{
   mulle_js_set_number_property( ctx, object, "type", paint->type);

   mulle_js_set_number_property( ctx, object, "startX", paint->start.x);
   mulle_js_set_number_property( ctx, object, "startY", paint->start.y);
   mulle_js_set_number_property( ctx, object, "endX", paint->end.x);
   mulle_js_set_number_property( ctx, object, "endY", paint->end.y);

   mulle_js_set_number_property( ctx, object, "rectX", paint->rect.origin.x);
   mulle_js_set_number_property( ctx, object, "rectY", paint->rect.origin.y);
   mulle_js_set_number_property( ctx, object, "rectW", paint->rect.size.width);
   mulle_js_set_number_property( ctx, object, "rectH", paint->rect.size.height);

   mulle_js_set_number_property( ctx, object, "cornerRadius", paint->cornerRadius);
   mulle_js_set_number_property( ctx, object, "feather", paint->feather);
   mulle_js_set_number_property( ctx, object, "innerRadius", paint->innerRadius);

   mulle_js_set_number_property( ctx, object, "innerR", paint->innerColor.r);
   mulle_js_set_number_property( ctx, object, "innerG", paint->innerColor.g);
   mulle_js_set_number_property( ctx, object, "innerB", paint->innerColor.b);
   mulle_js_set_number_property( ctx, object, "innerA", paint->innerColor.a);

   mulle_js_set_number_property( ctx, object, "outerR", paint->outerColor.r);
   mulle_js_set_number_property( ctx, object, "outerG", paint->outerColor.g);
   mulle_js_set_number_property( ctx, object, "outerB", paint->outerColor.b);
   mulle_js_set_number_property( ctx, object, "outerA", paint->outerColor.a);

   mulle_js_set_number_property( ctx, object, "image", paint->image);
   mulle_js_set_number_property( ctx, object, "angle", paint->angle);
   mulle_js_set_number_property( ctx, object, "alpha", paint->alpha);
}


static void   mulle_js_paint_load( JSContext *ctx, JSValue object, struct mulle_js_paint *paint)
{
   memset( paint, 0, sizeof( *paint));

   paint->type = (int) mulle_js_number_property( ctx, object, "type");

   paint->start.x = mulle_js_number_property( ctx, object, "startX");
   paint->start.y = mulle_js_number_property( ctx, object, "startY");
   paint->end.x   = mulle_js_number_property( ctx, object, "endX");
   paint->end.y   = mulle_js_number_property( ctx, object, "endY");

   paint->rect.origin.x    = mulle_js_number_property( ctx, object, "rectX");
   paint->rect.origin.y    = mulle_js_number_property( ctx, object, "rectY");
   paint->rect.size.width  = mulle_js_number_property( ctx, object, "rectW");
   paint->rect.size.height = mulle_js_number_property( ctx, object, "rectH");

   paint->cornerRadius = mulle_js_number_property( ctx, object, "cornerRadius");
   paint->feather      = mulle_js_number_property( ctx, object, "feather");
   paint->innerRadius  = mulle_js_number_property( ctx, object, "innerRadius");

   paint->innerColor.r = mulle_js_number_property( ctx, object, "innerR");
   paint->innerColor.g = mulle_js_number_property( ctx, object, "innerG");
   paint->innerColor.b = mulle_js_number_property( ctx, object, "innerB");
   paint->innerColor.a = mulle_js_number_property( ctx, object, "innerA");

   paint->outerColor.r = mulle_js_number_property( ctx, object, "outerR");
   paint->outerColor.g = mulle_js_number_property( ctx, object, "outerG");
   paint->outerColor.b = mulle_js_number_property( ctx, object, "outerB");
   paint->outerColor.a = mulle_js_number_property( ctx, object, "outerA");

   paint->image = (int) mulle_js_number_property( ctx, object, "image");
   paint->angle = mulle_js_number_property( ctx, object, "angle");
   paint->alpha = mulle_js_number_property( ctx, object, "alpha");
}


static JSValue   CGPaint_create( JSContext *ctx, struct mulle_js_paint *paint)
{
   JSGCRef   object_ref;
   JSValue   object;

   JS_AddGCRef( ctx, &object_ref);

   object_ref.val = mulle_js_new_tagged_object( ctx, MULLE_JS_CANVAS_TAG_PAINT);
   if( ! JS_IsException( object_ref.val))
      mulle_js_paint_store( ctx, object_ref.val, paint);

   object = object_ref.val;
   JS_DeleteGCRef( ctx, &object_ref);
   return( object);
}


static int   CGPaint_get( JSContext *ctx, JSValue value, struct mulle_js_paint *paint)
{
   if( mulle_js_tag_of_object( ctx, value) != MULLE_JS_CANVAS_TAG_PAINT)
      return( 0);
   mulle_js_paint_load( ctx, value, paint);
   return( 1);
}


//
// Gradient stops live on the JS paint object as one flat array of five numbers
// per stop: offset, r, g, b, a. Keeping them beside the descriptor fields means
// addColorStop: can append without disturbing the type/geometry properties that
// mulle_js_paint_store writes.
//
static void   CGPaint_append_stop( JSContext *ctx,
                                   JSValue object,
                                   CGFloat offset,
                                   CGColor color)
{
   JSGCRef   stops_ref;
   JSValue   stops;
   int       length;

   JS_AddGCRef( ctx, &stops_ref);

   stops_ref.val = JS_GetPropertyStr( ctx, object, MULLE_JS_CANVAS_STOPS_KEY);
   if( JS_IsException( stops_ref.val) ||
       JS_IsUndefined( stops_ref.val) ||
       JS_IsNull( stops_ref.val))
   {
      stops_ref.val = JS_NewArray( ctx, 0);
      if( ! JS_IsException( stops_ref.val))
         JS_SetPropertyStr( ctx, object, MULLE_JS_CANVAS_STOPS_KEY,
                            stops_ref.val);
   }

   stops = stops_ref.val;
   if( ! JS_IsException( stops) && ! JS_IsUndefined( stops))
   {
      length = (int) mulle_js_number_property( ctx, stops, "length");

      JS_SetPropertyUint32( ctx, stops, (uint32_t) (length + 0),
                            JS_NewFloat64( ctx, offset));
      JS_SetPropertyUint32( ctx, stops, (uint32_t) (length + 1),
                            JS_NewFloat64( ctx, color.r));
      JS_SetPropertyUint32( ctx, stops, (uint32_t) (length + 2),
                            JS_NewFloat64( ctx, color.g));
      JS_SetPropertyUint32( ctx, stops, (uint32_t) (length + 3),
                            JS_NewFloat64( ctx, color.b));
      JS_SetPropertyUint32( ctx, stops, (uint32_t) (length + 4),
                            JS_NewFloat64( ctx, color.a));
   }

   JS_DeleteGCRef( ctx, &stops_ref);
}


static void   CGPaint_apply_stops( JSContext *ctx,
                                   JSValue object,
                                   MulleGraphicsCanvasPaint *native)
{
   JSGCRef   stops_ref;
   JSValue   stops;
   JSValue   number;
   CGColor   color;
   double    value;
   int       length;
   int       i;

   JS_AddGCRef( ctx, &stops_ref);

   stops_ref.val = JS_GetPropertyStr( ctx, object, MULLE_JS_CANVAS_STOPS_KEY);
   stops         = stops_ref.val;
   if( ! JS_IsException( stops) &&
       ! JS_IsUndefined( stops) &&
       ! JS_IsNull( stops))
   {
      length = (int) mulle_js_number_property( ctx, stops, "length");
      for( i = 0; i + 4 < length; i += 5)
      {
         number = JS_GetPropertyUint32( ctx, stops, (uint32_t) (i + 1));
         value  = 0.0;
         if( ! JS_IsException( number) && ! JS_IsUndefined( number))
            JS_ToNumber( ctx, &value, number);
         color.r = (CGFloat) value;

         number = JS_GetPropertyUint32( ctx, stops, (uint32_t) (i + 2));
         value  = 0.0;
         if( ! JS_IsException( number) && ! JS_IsUndefined( number))
            JS_ToNumber( ctx, &value, number);
         color.g = (CGFloat) value;

         number = JS_GetPropertyUint32( ctx, stops, (uint32_t) (i + 3));
         value  = 0.0;
         if( ! JS_IsException( number) && ! JS_IsUndefined( number))
            JS_ToNumber( ctx, &value, number);
         color.b = (CGFloat) value;

         number = JS_GetPropertyUint32( ctx, stops, (uint32_t) (i + 4));
         value  = 0.0;
         if( ! JS_IsException( number) && ! JS_IsUndefined( number))
            JS_ToNumber( ctx, &value, number);
         color.a = (CGFloat) value;

         number = JS_GetPropertyUint32( ctx, stops, (uint32_t) (i + 0));
         value  = 0.0;
         if( ! JS_IsException( number) && ! JS_IsUndefined( number))
            JS_ToNumber( ctx, &value, number);

         [native addColorStop:(CGFloat) value
                        color:color];
      }
   }

   JS_DeleteGCRef( ctx, &stops_ref);
}


static MulleGraphicsCanvasPaint   *CGPaint_native( JSContext *ctx, JSValue value)
{
   struct mulle_js_paint           paint;
   MulleGraphicsCanvasPaint        *native;

   if( ! CGPaint_get( ctx, value, &paint))
      return( nil);

   native = [MulleGraphicsCanvasPaint instance];
   [native setType:paint.type];
   [native setStart:paint.start];
   [native setEnd:paint.end];
   [native setRect:paint.rect];
   [native setCornerRadius:paint.cornerRadius];
   [native setFeather:paint.feather];
   [native setInnerRadius:paint.innerRadius];
   [native setInnerColor:paint.innerColor];
   [native setOuterColor:paint.outerColor];
   [native setTextureID:(CGTextureID) paint.image];
   [native setAngle:paint.angle];
   [native setAlpha:paint.alpha];

   CGPaint_apply_stops( ctx, value, native);
   return( native);
}


static CGColor   getBackgroundColor( JSContext *ctx)
{
   CGColor   color;
   JSValue   background;

   background = mulle_js_lookup_global( ctx, "background");
   if( mulle_js_cgcolor_of( ctx, background, &color))
      return( color);

   return( CGColorMakeWithHexColor( 0x000000FF));
}


static MulleGraphicsCanvasPath   *CGPath2D_of_value( JSContext *ctx, JSValue value)
{
   if( mulle_js_tag_of_object( ctx, value) != MULLE_JS_CANVAS_TAG_PATH)
      return( NULL);
   return( JS_GetOpaque( ctx, value));
}


static void   CGContext_radii_argument( JSContext *ctx,
                                        int argc,
                                        JSValue *argv,
                                        int index,
                                        double radii[ 4])
{
   JSValue   value;
   double    length;
   double    radius;
   int       i;
   int       n;

   radii[ 0] = 0.0;
   radii[ 1] = 0.0;
   radii[ 2] = 0.0;
   radii[ 3] = 0.0;

   if( index >= argc)
      return;

   value = argv[ index];
   if( JS_IsArray( ctx, value))
   {
      length = mulle_js_number_property( ctx, value, "length");
      n      = length > 4.0 ? 4 : (int) length;
      if( n < 1)
         return;

      for( i = 0; i < n; i++)
      {
         radius = 0.0;
         JS_ToNumber( ctx, &radius,
                      JS_GetPropertyUint32( ctx, value, (uint32_t) i));
         radii[ i] = radius;
      }

      switch( n)
      {
      case 1 :
         radii[ 1] = radii[ 0];
         radii[ 2] = radii[ 0];
         radii[ 3] = radii[ 0];
         break;
      case 2 :
         radii[ 2] = radii[ 0];
         radii[ 3] = radii[ 1];
         break;
      case 3 :
         radii[ 3] = radii[ 1];
         break;
      }
      return;
   }

   radius    = mulle_js_number_argument( ctx, argc, argv, index);
   radii[ 0] = radius;
   radii[ 1] = radius;
   radii[ 2] = radius;
   radii[ 3] = radius;
}


static JSValue   Path2D_create( JSContext *ctx, JSValue *this_val, int argc, JSValue *argv)
{
   MulleGraphicsCanvasPath   *path;
   MulleGraphicsCanvasPath   *source;
   MulleJS                   *js;
   NSString                  *key;
   JSValue                    object;
   JSGCRef                    object_ref;
   CGAffineTransform          transform;
   char                      *svg;

   path = NULL;
   if( argc > 0 &&
       (source = CGPath2D_of_value( ctx, argv[ 0])))
   {
      path = [MulleGraphicsCanvasPath path];
      if( path)
      {
         transform = CGAffineTransformMakeIdentityInline();
         [path addPath:source
             transform:transform];
      }
   }
   else
      if( argc > 0)
      {
         svg = mulle_js_copy_argument( ctx, argc, argv, 0);
         if( svg)
         {
            path = [MulleGraphicsCanvasPath pathWithSVGString:svg];
            mulle_free( svg);
         }
      }

   if( ! path)
      path = [MulleGraphicsCanvasPath path];
   if( ! path)
      return( JS_UNDEFINED);

   js = (MulleJS *) JS_GetContextOpaque( ctx);
   if( js)
   {
      key = [NSString stringWithFormat:@"Path2D-%p", path];
      [js setObject:path
             forKey:key];
   }

   JS_AddGCRef( ctx, &object_ref);
   object_ref.val = mulle_js_new_tagged_object( ctx, MULLE_JS_CANVAS_TAG_PATH);
   if( ! JS_IsException( object_ref.val))
      JS_SetOpaque( ctx, object_ref.val, path);

   object = object_ref.val;
   JS_DeleteGCRef( ctx, &object_ref);
   return( object);
}


static JSValue   Path2D_function_moveTo( JSContext *ctx, JSValue *this_val, int argc, JSValue *argv)
{
   MulleGraphicsCanvasPath   *path;

   path = CGPath2D_of_value( ctx, *this_val);
   if( path)
      [path moveToX:mulle_js_number_argument( ctx, argc, argv, 0)
                 y:mulle_js_number_argument( ctx, argc, argv, 1)];
   return( JS_UNDEFINED);
}


static JSValue   Path2D_function_lineTo( JSContext *ctx, JSValue *this_val, int argc, JSValue *argv)
{
   MulleGraphicsCanvasPath   *path;

   path = CGPath2D_of_value( ctx, *this_val);
   if( path)
      [path lineToX:mulle_js_number_argument( ctx, argc, argv, 0)
                 y:mulle_js_number_argument( ctx, argc, argv, 1)];
   return( JS_UNDEFINED);
}


static JSValue   Path2D_function_quadraticCurveTo( JSContext *ctx, JSValue *this_val, int argc, JSValue *argv)
{
   MulleGraphicsCanvasPath   *path;

   path = CGPath2D_of_value( ctx, *this_val);
   if( path)
      [path quadraticCurveToCX:mulle_js_number_argument( ctx, argc, argv, 0)
                            cY:mulle_js_number_argument( ctx, argc, argv, 1)
                             x:mulle_js_number_argument( ctx, argc, argv, 2)
                             y:mulle_js_number_argument( ctx, argc, argv, 3)];
   return( JS_UNDEFINED);
}


static JSValue   Path2D_function_bezierCurveTo( JSContext *ctx, JSValue *this_val, int argc, JSValue *argv)
{
   MulleGraphicsCanvasPath   *path;

   path = CGPath2D_of_value( ctx, *this_val);
   if( path)
      [path bezierCurveToC1X:mulle_js_number_argument( ctx, argc, argv, 0)
                          c1Y:mulle_js_number_argument( ctx, argc, argv, 1)
                          c2X:mulle_js_number_argument( ctx, argc, argv, 2)
                          c2Y:mulle_js_number_argument( ctx, argc, argv, 3)
                            x:mulle_js_number_argument( ctx, argc, argv, 4)
                            y:mulle_js_number_argument( ctx, argc, argv, 5)];
   return( JS_UNDEFINED);
}


static JSValue   Path2D_function_arcTo( JSContext *ctx, JSValue *this_val, int argc, JSValue *argv)
{
   MulleGraphicsCanvasPath   *path;

   path = CGPath2D_of_value( ctx, *this_val);
   if( path)
      [path arcToX1:mulle_js_number_argument( ctx, argc, argv, 0)
                  y1:mulle_js_number_argument( ctx, argc, argv, 1)
                  x2:mulle_js_number_argument( ctx, argc, argv, 2)
                  y2:mulle_js_number_argument( ctx, argc, argv, 3)
              radius:mulle_js_number_argument( ctx, argc, argv, 4)];
   return( JS_UNDEFINED);
}


static JSValue   Path2D_function_rect( JSContext *ctx, JSValue *this_val, int argc, JSValue *argv)
{
   MulleGraphicsCanvasPath   *path;
   CGRect                     rect;

   path = CGPath2D_of_value( ctx, *this_val);
   if( path)
   {
      rect.origin.x    = mulle_js_number_argument( ctx, argc, argv, 0);
      rect.origin.y    = mulle_js_number_argument( ctx, argc, argv, 1);
      rect.size.width  = mulle_js_number_argument( ctx, argc, argv, 2);
      rect.size.height = mulle_js_number_argument( ctx, argc, argv, 3);
      [path rect:rect];
   }
   return( JS_UNDEFINED);
}


static JSValue   Path2D_function_arc( JSContext *ctx, JSValue *this_val, int argc, JSValue *argv)
{
   MulleGraphicsCanvasPath   *path;
   int                        counterClockwise;

   path = CGPath2D_of_value( ctx, *this_val);
   if( path)
   {
      counterClockwise = mulle_js_boolean_argument( ctx, argc, argv, 5);
      [path arcX:mulle_js_number_argument( ctx, argc, argv, 0)
                y:mulle_js_number_argument( ctx, argc, argv, 1)
           radius:mulle_js_number_argument( ctx, argc, argv, 2)
       startAngle:mulle_js_number_argument( ctx, argc, argv, 3)
         endAngle:mulle_js_number_argument( ctx, argc, argv, 4)
 counterClockwise:counterClockwise];
   }
   return( JS_UNDEFINED);
}


static JSValue   Path2D_function_ellipse( JSContext *ctx, JSValue *this_val, int argc, JSValue *argv)
{
   MulleGraphicsCanvasPath   *path;
   int                        counterClockwise;

   path = CGPath2D_of_value( ctx, *this_val);
   if( path)
   {
      counterClockwise = mulle_js_boolean_argument( ctx, argc, argv, 7);
      [path ellipseX:mulle_js_number_argument( ctx, argc, argv, 0)
                   y:mulle_js_number_argument( ctx, argc, argv, 1)
                  rx:mulle_js_number_argument( ctx, argc, argv, 2)
                  ry:mulle_js_number_argument( ctx, argc, argv, 3)
            rotation:mulle_js_number_argument( ctx, argc, argv, 4)
          startAngle:mulle_js_number_argument( ctx, argc, argv, 5)
            endAngle:mulle_js_number_argument( ctx, argc, argv, 6)
    counterClockwise:counterClockwise];
   }
   return( JS_UNDEFINED);
}


static JSValue   Path2D_function_roundRect( JSContext *ctx, JSValue *this_val, int argc, JSValue *argv)
{
   MulleGraphicsCanvasPath   *path;
   CGRect                     rect;
   double                     radii[ 4];

   path = CGPath2D_of_value( ctx, *this_val);
   if( path)
   {
      CGContext_radii_argument( ctx, argc, argv, 4, radii);
      rect.origin.x    = mulle_js_number_argument( ctx, argc, argv, 0);
      rect.origin.y    = mulle_js_number_argument( ctx, argc, argv, 1);
      rect.size.width  = mulle_js_number_argument( ctx, argc, argv, 2);
      rect.size.height = mulle_js_number_argument( ctx, argc, argv, 3);
      [path roundRectVarying:rect
                     topLeft:radii[ 0]
                    topRight:radii[ 1]
                 bottomRight:radii[ 2]
                  bottomLeft:radii[ 3]];
   }
   return( JS_UNDEFINED);
}


static JSValue   Path2D_function_closePath( JSContext *ctx, JSValue *this_val, int argc, JSValue *argv)
{
   MulleGraphicsCanvasPath   *path;

   path = CGPath2D_of_value( ctx, *this_val);
   if( path)
      [path closePath];
   return( JS_UNDEFINED);
}


static JSValue   Path2D_function_addPath( JSContext *ctx, JSValue *this_val, int argc, JSValue *argv)
{
   MulleGraphicsCanvasPath   *path;
   MulleGraphicsCanvasPath   *source;
   CGAffineTransform          transform;
   double                     matrix[ 6];
   int                        i;

   path = CGPath2D_of_value( ctx, *this_val);
   if( ! path || argc < 1)
      return( JS_UNDEFINED);

   source = CGPath2D_of_value( ctx, argv[ 0]);
   if( ! source)
      return( JS_UNDEFINED);

   matrix[ 0] = 1.0;
   matrix[ 1] = 0.0;
   matrix[ 2] = 0.0;
   matrix[ 3] = 1.0;
   matrix[ 4] = 0.0;
   matrix[ 5] = 0.0;

   if( argc >= 7)
   {
      for( i = 0; i < 6; i++)
         matrix[ i] = mulle_js_number_argument( ctx, argc, argv, i + 1);
   }
   else
      if( argc > 1)
      {
         matrix[ 0] = mulle_js_number_property( ctx, argv[ 1], "a");
         matrix[ 1] = mulle_js_number_property( ctx, argv[ 1], "b");
         matrix[ 2] = mulle_js_number_property( ctx, argv[ 1], "c");
         matrix[ 3] = mulle_js_number_property( ctx, argv[ 1], "d");
         matrix[ 4] = mulle_js_number_property( ctx, argv[ 1], "e");
         matrix[ 5] = mulle_js_number_property( ctx, argv[ 1], "f");
      }

   transform = (CGAffineTransform) { matrix[ 0], matrix[ 1],
                                     matrix[ 2], matrix[ 3],
                                     matrix[ 4], matrix[ 5] };
   [path addPath:source
       transform:transform];
   return( JS_UNDEFINED);
}


/*
 * Canvas methods
 */
static JSValue   CGContext_function_createLayer( JSContext *ctx, JSValue *this_val, int argc, JSValue *argv)
{
   MulleGraphicsCanvas   *canvas;
   CGFramebuffer         *framebuffer;
   JSValue               *args;
   JSValue               object;
   double                height;
   double                width;
   int                   n;

   n = CGContext_arguments( ctx, this_val, argc, argv, &canvas, &args);
   if( ! canvas)
      return( JS_UNDEFINED);

   width  = mulle_js_number_argument( ctx, n, args, 0);
   height = mulle_js_number_argument( ctx, n, args, 1);

   framebuffer = [canvas createLayerWithWidth:width
                                      height:height];
   if( ! framebuffer)
      return( JS_UNDEFINED);

   object = mulle_js_push_CGImage( ctx,
                                   (int) [framebuffer textureID],
                                   (float) width,
                                   (float) height,
                                   (int) [framebuffer textureFlags]);
   if( ! JS_IsException( object))
      JS_SetOpaque( ctx, object, framebuffer);
   return( object);
}


static JSValue   CGContext_function_setTarget( JSContext *ctx, JSValue *this_val, int argc, JSValue *argv)
{
   MulleGraphicsCanvas   *canvas;
   CGFramebuffer         *framebuffer;
   JSValue               *args;
   JSValue               target;
   CGFloat               height;
   CGFloat               width;
   int                   n;

   n = CGContext_arguments( ctx, this_val, argc, argv, &canvas, &args);
   if( ! canvas)
      return( JS_UNDEFINED);

   target = n > 0 ? args[ 0] : JS_UNDEFINED;
   if( JS_IsNull( target) || JS_IsUndefined( target))
   {
      if( [canvas setTarget:nil])
         CGContext_setCanvasSize( ctx, *this_val, [canvas width], [canvas height]);
      return( JS_UNDEFINED);
   }

   framebuffer = CGContext_framebuffer_of_value( ctx, target);
   if( ! framebuffer || [framebuffer context] != [canvas context])
      return( JS_UNDEFINED);

   [canvas setTarget:framebuffer];
   width  = [framebuffer bitmapSize].width;
   height = [framebuffer bitmapSize].height;
   CGContext_setCanvasSize( ctx, *this_val, width, height);
   return( JS_UNDEFINED);
}


static int   CGContext_shaderTarget( JSContext *ctx,
                                     JSValue value,
                                     CGFramebuffer **p_target)
{
   JSValue         targetValue;
   CGFramebuffer   *target;

   *p_target = NULL;
   if( JS_IsException( value) || JS_IsUndefined( value) || JS_IsNull( value))
      return( 1);

   targetValue = value;
   if( mulle_js_tag_of_object( ctx, value) != MULLE_JS_CANVAS_TAG_IMAGE)
   {
      targetValue = JS_GetPropertyStr( ctx, value, "target");
      if( JS_IsException( targetValue))
         return( 0);
      if( JS_IsUndefined( targetValue) || JS_IsNull( targetValue))
         return( 1);
   }

   target = CGContext_framebuffer_of_value( ctx, targetValue);
   if( ! target)
      return( 0);

   *p_target = target;
   return( 1);
}


static JSValue   CGContext_function_applyShader( JSContext *ctx, JSValue *this_val, int argc, JSValue *argv)
{
   MulleGraphicsCanvas   *canvas;
   CGFramebuffer         *framebuffer;
   CGFramebuffer         *target;
   CGFramebuffer         *image;
   JSValue               *args;
   JSValue               object;
   JSValue               uniformsValue;
   JSValue               layerValue;
   char                  *fragmentSource;
   struct CGUniform      *uniforms;
   NSUInteger            count;
   NSUInteger            height;
   NSUInteger            width;
   int                   n;

   n = CGContext_arguments( ctx, this_val, argc, argv, &canvas, &args);
   if( ! canvas)
      return( JS_UNDEFINED);

   object      = JS_UNDEFINED;
   layerValue  = n > 0 ? args[ 0] : JS_UNDEFINED;
   framebuffer = CGContext_framebuffer_of_value( ctx, layerValue);
   if( ! framebuffer || [framebuffer context] != [canvas context])
      return( JS_UNDEFINED);

   width  = (NSUInteger) [framebuffer bitmapSize].width;
   height = (NSUInteger) [framebuffer bitmapSize].height;

   fragmentSource = mulle_js_copy_argument( ctx, n, args, 1);
   if( ! fragmentSource)
      return( JS_UNDEFINED);

   uniformsValue = n > 2 ? args[ 2] : JS_UNDEFINED;

   target = NULL;
   if( n > 3 && ! CGContext_shaderTarget( ctx, args[ 3], &target))
   {
      mulle_free( fragmentSource);
      return( JS_UNDEFINED);
   }

   count = CGContext_collectUniforms( ctx, uniformsValue, width, height, &uniforms);
   image = [canvas applyShaderToLayer:framebuffer
                      fragmentSource:fragmentSource
                            uniforms:uniforms
                               count:count
                              target:target];
   CGContext_freeUniforms( uniforms, count);
   mulle_free( fragmentSource);

   if( image)
   {
      object = mulle_js_push_CGImage( ctx,
                                      (int) [image textureID],
                                      (float) [image bitmapSize].width,
                                      (float) [image bitmapSize].height,
                                      (int) [image textureFlags]);
      if( ! JS_IsException( object))
         JS_SetOpaque( ctx, object, image);
   }
   return( object);
}


static JSValue   CGContext_function_setupForEffectRender( JSContext *ctx, JSValue *this_val, int argc, JSValue *argv)
{
   MulleGraphicsCanvas   *canvas;
   JSValue               *args;
   int                   n;

   n = CGContext_arguments( ctx, this_val, argc, argv, &canvas, &args);
   MULLE_C_UNUSED( n);
   MULLE_C_UNUSED( args);

   if( canvas)
      [canvas setupForEffectRender];
   return( JS_UNDEFINED);
}


static JSValue   CGContext_function_composite( JSContext *ctx, JSValue *this_val, int argc, JSValue *argv)
{
   MulleGraphicsCanvas   *canvas;
   CGFramebuffer         *framebuffer;
   CGRect                rect;
   JSValue               *args;
   JSValue               image;
   int                   n;

   n = CGContext_arguments( ctx, this_val, argc, argv, &canvas, &args);
   if( ! canvas)
      return( JS_UNDEFINED);

   image       = n > 0 ? args[ 0] : JS_UNDEFINED;
   framebuffer = CGContext_framebuffer_of_value( ctx, image);
   if( ! framebuffer || [framebuffer context] != [canvas context])
      return( JS_UNDEFINED);

   rect.origin.x    = mulle_js_number_argument( ctx, n, args, 1);
   rect.origin.y    = mulle_js_number_argument( ctx, n, args, 2);
   rect.size.width  = mulle_js_number_argument( ctx, n, args, 3);
   rect.size.height = mulle_js_number_argument( ctx, n, args, 4);

   [canvas compositeImage:framebuffer
                     rect:rect];
   return( JS_UNDEFINED);
}


static JSValue   CGContext_function_createRadialGradient( JSContext *ctx, JSValue *this_val, int argc, JSValue *argv)
{
   struct mulle_js_paint   paint;
   JSValue                 *args;
   MulleGraphicsCanvas     *canvas;
   float                   cx1, cy1, inr, outr;
   int                     n;

   n = CGContext_arguments( ctx, this_val, argc, argv, &canvas, &args);

   cx1  = mulle_js_number_argument( ctx, n, args, 0);
   cy1  = mulle_js_number_argument( ctx, n, args, 1);
   inr  = mulle_js_number_argument( ctx, n, args, 2);
   outr = mulle_js_number_argument( ctx, n, args, 5);

   memset( &paint, 0, sizeof( paint));
   paint.type        = MULLE_JS_PAINT_RADIAL_GRADIENT;
   paint.start       = CGPointMake( cx1, cy1);
   paint.innerRadius = inr;
   paint.feather     = outr;
   paint.innerColor  = CGColorMakeWithHexColor( 0x000000FF);
   paint.outerColor  = CGColorMakeWithHexColor( 0xFFFFFFFF);

   return( CGPaint_create( ctx, &paint));
}


static JSValue   CGContext_global_function_radialGradient( JSContext *ctx, JSValue *this_val, int argc, JSValue *argv)
{
   struct mulle_js_paint   paint;
   JSValue                 *args;
   MulleGraphicsCanvas     *canvas;
   CGColor                  color1;
   CGColor                  color2;
   float                    cx1, cy1, inr, outr;
   int                      n;

   n = CGContext_arguments( ctx, this_val, argc, argv, &canvas, &args);

   cx1  = mulle_js_number_argument( ctx, n, args, 0);
   cy1  = mulle_js_number_argument( ctx, n, args, 1);
   inr  = mulle_js_number_argument( ctx, n, args, 2);
   outr = mulle_js_number_argument( ctx, n, args, 3);

   if( ! mulle_js_cgcolor_of( ctx, n > 4 ? args[ 4] : JS_UNDEFINED, &color1) ||
       ! mulle_js_cgcolor_of( ctx, n > 5 ? args[ 5] : JS_UNDEFINED, &color2))
      return( JS_UNDEFINED);

   memset( &paint, 0, sizeof( paint));
   paint.type        = MULLE_JS_PAINT_RADIAL_GRADIENT;
   paint.start       = CGPointMake( cx1, cy1);
   paint.innerRadius = inr;
   paint.feather     = outr;
   paint.innerColor  = color1;
   paint.outerColor  = color2;

   return( CGPaint_create( ctx, &paint));
}


static JSValue   CGContext_function_createLinearGradient( JSContext *ctx, JSValue *this_val, int argc, JSValue *argv)
{
   struct mulle_js_paint   paint;
   JSValue                 *args;
   MulleGraphicsCanvas     *canvas;
   float                   sx, sy, ex, ey;
   int                     n;

   n = CGContext_arguments( ctx, this_val, argc, argv, &canvas, &args);

   sx = mulle_js_number_argument( ctx, n, args, 0);
   sy = mulle_js_number_argument( ctx, n, args, 1);
   ex = mulle_js_number_argument( ctx, n, args, 2);
   ey = mulle_js_number_argument( ctx, n, args, 3);

   memset( &paint, 0, sizeof( paint));
   paint.type       = MULLE_JS_PAINT_LINEAR_GRADIENT;
   paint.start      = CGPointMake( sx, sy);
   paint.end        = CGPointMake( ex, ey);
   paint.innerColor = CGColorMakeWithHexColor( 0x000000FF);
   paint.outerColor = CGColorMakeWithHexColor( 0xFFFFFFFF);

   return( CGPaint_create( ctx, &paint));
}


static JSValue   CGContext_global_function_linearGradient( JSContext *ctx, JSValue *this_val, int argc, JSValue *argv)
{
   struct mulle_js_paint   paint;
   JSValue                 *args;
   MulleGraphicsCanvas     *canvas;
   CGColor                  color1;
   CGColor                  color2;
   float                    sx, sy, ex, ey;
   int                      n;

   n = CGContext_arguments( ctx, this_val, argc, argv, &canvas, &args);

   sx = mulle_js_number_argument( ctx, n, args, 0);
   sy = mulle_js_number_argument( ctx, n, args, 1);
   ex = mulle_js_number_argument( ctx, n, args, 2);
   ey = mulle_js_number_argument( ctx, n, args, 3);

   if( ! mulle_js_cgcolor_of( ctx, n > 4 ? args[ 4] : JS_UNDEFINED, &color1) ||
       ! mulle_js_cgcolor_of( ctx, n > 5 ? args[ 5] : JS_UNDEFINED, &color2))
      return( JS_UNDEFINED);

   memset( &paint, 0, sizeof( paint));
   paint.type       = MULLE_JS_PAINT_LINEAR_GRADIENT;
   paint.start      = CGPointMake( sx, sy);
   paint.end        = CGPointMake( ex, ey);
   paint.innerColor = color1;
   paint.outerColor = color2;

   return( CGPaint_create( ctx, &paint));
}


static JSValue   CGContext_global_function_boxGradient( JSContext *ctx, JSValue *this_val, int argc, JSValue *argv)
{
   struct mulle_js_paint   paint;
   JSValue                 *args;
   MulleGraphicsCanvas     *canvas;
   CGColor                  color1;
   CGColor                  color2;
   float                    x, y, w, h, r, f;
   int                      n;

   n = CGContext_arguments( ctx, this_val, argc, argv, &canvas, &args);

   x = mulle_js_number_argument( ctx, n, args, 0);
   y = mulle_js_number_argument( ctx, n, args, 1);
   w = mulle_js_number_argument( ctx, n, args, 2);
   h = mulle_js_number_argument( ctx, n, args, 3);
   r = mulle_js_number_argument( ctx, n, args, 4);
   f = mulle_js_number_argument( ctx, n, args, 5);

   if( ! mulle_js_cgcolor_of( ctx, n > 6 ? args[ 6] : JS_UNDEFINED, &color1) ||
       ! mulle_js_cgcolor_of( ctx, n > 7 ? args[ 7] : JS_UNDEFINED, &color2))
      return( JS_UNDEFINED);

   memset( &paint, 0, sizeof( paint));
   paint.type         = MULLE_JS_PAINT_BOX_GRADIENT;
   paint.rect         = CGRectMake( x, y, w, h);
   paint.cornerRadius = r;
   paint.feather      = f;
   paint.innerColor   = color1;
   paint.outerColor   = color2;

   return( CGPaint_create( ctx, &paint));
}


int   mulle_js_parse_repetition( char *s, int flags)
{
   if( ! s)
      return( flags);

   switch( *s)
   {
   case 'r' :
      if( ! strncmp( "repeat", s, 6))
      {
         s = &s[ 6];
         if( ! strcmp( "-x", s))
            flags = CGImageFlagRepeatX;
         else
            if( ! strcmp( "-y", s))
               flags = CGImageFlagRepeatY;
            else
               flags = CGImageFlagRepeatX | CGImageFlagRepeatY;
      }
      break;

   case 'n' :
      if( ! strncmp( "no-repeat", s, 9))
         flags = 0;
      break;
   }
   return( flags);
}


static JSValue   CGContext_function_createPattern( JSContext *ctx, JSValue *this_val, int argc, JSValue *argv)
{
   MulleGraphicsCanvas        *canvas;
   MulleGraphicsCanvasPaint   *paint;
   CGImage                    *image;
   JSValue                    *args;
   JSValue                     imageValue;
   char                       *repetition;
   int                        n;

   n = CGContext_arguments( ctx, this_val, argc, argv, &canvas, &args);
   if( ! canvas)
      return( JS_UNDEFINED);

   imageValue = n > 0 ? args[ 0] : JS_UNDEFINED;
   if( mulle_js_tag_of_object( ctx, imageValue) != MULLE_JS_CANVAS_TAG_IMAGE)
      return( JS_UNDEFINED);

   image = JS_GetOpaque( ctx, imageValue);
   if( ! image)
      return( JS_UNDEFINED);

   repetition = mulle_js_copy_argument( ctx, n, args, 1);
   paint      = [canvas createPatternWithImage:image
                                    repetition:repetition];
   mulle_free( repetition);

   if( ! paint)
      return( JS_UNDEFINED);

   {
      struct mulle_js_paint   p;

      memset( &p, 0, sizeof( p));
      p.type  = MULLE_JS_PAINT_IMAGE_PATTERN;
      p.rect  = [paint rect];
      p.image = (int) [paint textureID];
      p.angle = [paint angle];
      p.alpha = [paint alpha];
      return( CGPaint_create( ctx, &p));
   }
}


static JSValue   CGContext_function_imagePattern( JSContext *ctx, JSValue *this_val, int argc, JSValue *argv)
{
   struct mulle_js_paint    paint;
   struct mulle_js_cgimage  image;
   JSValue                  *args;
   MulleGraphicsCanvas      *canvas;
   float                    ox, oy, ex, ey, angle, alpha;
   int                      n;

   n = CGContext_arguments( ctx, this_val, argc, argv, &canvas, &args);

   ox    = mulle_js_number_argument( ctx, n, args, 0);
   oy    = mulle_js_number_argument( ctx, n, args, 1);
   ex    = mulle_js_number_argument( ctx, n, args, 2);
   ey    = mulle_js_number_argument( ctx, n, args, 3);
   angle = mulle_js_number_argument( ctx, n, args, 4);
   alpha = mulle_js_number_argument( ctx, n, args, 6);

   if( ! mulle_js_cgimage_of( ctx, n > 5 ? args[ 5] : JS_UNDEFINED, &image))
      return( JS_UNDEFINED);

   memset( &paint, 0, sizeof( paint));
   paint.type  = MULLE_JS_PAINT_IMAGE_PATTERN;
   paint.rect  = CGRectMake( ox, oy, ex, ey);
   paint.angle = angle;
   paint.image = image.handle;
   paint.alpha = alpha;

   return( CGPaint_create( ctx, &paint));
}


static JSValue   CGContext_function_save( JSContext *ctx, JSValue *this_val, int argc, JSValue *argv)
{
   MulleGraphicsCanvas   *canvas;
   JSValue                object;
   JSValue               *args;

   CGContext_arguments( ctx, this_val, argc, argv, &canvas, &args);
   if( canvas)
   {
      object = CGContext_object_of( ctx, this_val, argc, argv);
      [canvas save];
      CGContext_state_save( ctx, object);
   }
   return( JS_UNDEFINED);
}


static JSValue   CGContext_function_restore( JSContext *ctx, JSValue *this_val, int argc, JSValue *argv)
{
   MulleGraphicsCanvas   *canvas;
   JSValue                object;
   JSValue               *args;

   CGContext_arguments( ctx, this_val, argc, argv, &canvas, &args);
   if( canvas)
   {
      object = CGContext_object_of( ctx, this_val, argc, argv);
      [canvas restore];
      CGContext_state_restore( ctx, object);
   }
   return( JS_UNDEFINED);
}


static JSValue   CGContext_function_reset( JSContext *ctx, JSValue *this_val, int argc, JSValue *argv)
{
   MulleGraphicsCanvas   *canvas;
   JSValue                object;
   JSValue               *args;

   CGContext_arguments( ctx, this_val, argc, argv, &canvas, &args);
   if( canvas)
   {
      object = CGContext_object_of( ctx, this_val, argc, argv);
      [canvas reset];
      CGContext_state_reset( ctx, object);
   }
   return( JS_UNDEFINED);
}


static JSValue   CGContext_function_getTransform( JSContext *ctx, JSValue *this_val, int argc, JSValue *argv)
{
   MulleGraphicsCanvas   *canvas;
   JSValue               *args;
   JSValue                object;
   JSGCRef                object_ref;
   CGAffineTransform      transform;

   CGContext_arguments( ctx, this_val, argc, argv, &canvas, &args);
   if( ! canvas)
      return( JS_UNDEFINED);

   transform = [canvas currentTransform];

   JS_AddGCRef( ctx, &object_ref);
   object_ref.val = JS_NewObject( ctx);
   if( ! JS_IsException( object_ref.val))
   {
      mulle_js_set_number_property( ctx, object_ref.val, "a", transform.a);
      mulle_js_set_number_property( ctx, object_ref.val, "b", transform.b);
      mulle_js_set_number_property( ctx, object_ref.val, "c", transform.c);
      mulle_js_set_number_property( ctx, object_ref.val, "d", transform.d);
      mulle_js_set_number_property( ctx, object_ref.val, "e", transform.tx);
      mulle_js_set_number_property( ctx, object_ref.val, "f", transform.ty);
   }

   object = object_ref.val;
   JS_DeleteGCRef( ctx, &object_ref);
   return( object);
}


static JSValue   CGContext_function_resetTransform( JSContext *ctx, JSValue *this_val, int argc, JSValue *argv)
{
   MulleGraphicsCanvas   *canvas;
   JSValue               *args;

   CGContext_arguments( ctx, this_val, argc, argv, &canvas, &args);
   if( canvas)
      [canvas resetTransform];
   return( JS_UNDEFINED);
}


static JSValue   CGContext_function_setTransform( JSContext *ctx, JSValue *this_val, int argc, JSValue *argv)
{
   MulleGraphicsCanvas   *canvas;
   JSValue               *args;
   int                   n;

   n = CGContext_arguments( ctx, this_val, argc, argv, &canvas, &args);
   if( ! canvas)
      return( JS_UNDEFINED);

   if( n == 1)
   {
      [canvas setTransformA:mulle_js_number_property( ctx, args[ 0], "a")
                          b:mulle_js_number_property( ctx, args[ 0], "b")
                          c:mulle_js_number_property( ctx, args[ 0], "c")
                          d:mulle_js_number_property( ctx, args[ 0], "d")
                          e:mulle_js_number_property( ctx, args[ 0], "e")
                          f:mulle_js_number_property( ctx, args[ 0], "f")];
      return( JS_UNDEFINED);
   }

   [canvas setTransformA:mulle_js_number_argument( ctx, n, args, 0)
                       b:mulle_js_number_argument( ctx, n, args, 1)
                       c:mulle_js_number_argument( ctx, n, args, 2)
                       d:mulle_js_number_argument( ctx, n, args, 3)
                       e:mulle_js_number_argument( ctx, n, args, 4)
                       f:mulle_js_number_argument( ctx, n, args, 5)];
   return( JS_UNDEFINED);
}


static JSValue   CGContext_function_transform( JSContext *ctx, JSValue *this_val, int argc, JSValue *argv)
{
   MulleGraphicsCanvas   *canvas;
   JSValue               *args;
   int                   n;

   n = CGContext_arguments( ctx, this_val, argc, argv, &canvas, &args);
   if( ! canvas)
      return( JS_UNDEFINED);

   [canvas transformA:mulle_js_number_argument( ctx, n, args, 0)
                    b:mulle_js_number_argument( ctx, n, args, 1)
                    c:mulle_js_number_argument( ctx, n, args, 2)
                    d:mulle_js_number_argument( ctx, n, args, 3)
                    e:mulle_js_number_argument( ctx, n, args, 4)
                    f:mulle_js_number_argument( ctx, n, args, 5)];
   return( JS_UNDEFINED);
}


static JSValue   CGContext_function_arc( JSContext *ctx, JSValue *this_val, int argc, JSValue *argv)
{
   MulleGraphicsCanvas   *canvas;
   JSValue               *args;
   int                   direction;
   int                   n;

   n = CGContext_arguments( ctx, this_val, argc, argv, &canvas, &args);
   if( ! canvas)
      return( JS_UNDEFINED);

   direction = 0;
   if( mulle_js_has_argument( n, 5))
      direction = mulle_js_boolean_argument( ctx, n, args, 5);

   [canvas arcX:mulle_js_number_argument( ctx, n, args, 0)
             y:mulle_js_number_argument( ctx, n, args, 1)
        radius:mulle_js_number_argument( ctx, n, args, 2)
    startAngle:mulle_js_number_argument( ctx, n, args, 3)
      endAngle:mulle_js_number_argument( ctx, n, args, 4)
counterClockwise:direction];
   return( JS_UNDEFINED);
}


static JSValue   CGContext_function_arcTo( JSContext *ctx, JSValue *this_val, int argc, JSValue *argv)
{
   MulleGraphicsCanvas   *canvas;
   JSValue               *args;
   int                   n;

   n = CGContext_arguments( ctx, this_val, argc, argv, &canvas, &args);
   if( ! canvas)
      return( JS_UNDEFINED);

   [canvas arcToX1:mulle_js_number_argument( ctx, n, args, 0)
               y1:mulle_js_number_argument( ctx, n, args, 1)
               x2:mulle_js_number_argument( ctx, n, args, 2)
               y2:mulle_js_number_argument( ctx, n, args, 3)
           radius:mulle_js_number_argument( ctx, n, args, 4)];
   return( JS_UNDEFINED);
}


static JSValue   CGContext_function_bezierCurveTo( JSContext *ctx, JSValue *this_val, int argc, JSValue *argv)
{
   MulleGraphicsCanvas   *canvas;
   JSValue               *args;
   int                   n;

   n = CGContext_arguments( ctx, this_val, argc, argv, &canvas, &args);
   if( ! canvas)
      return( JS_UNDEFINED);

   [canvas bezierCurveToC1X:mulle_js_number_argument( ctx, n, args, 0)
                       c1Y:mulle_js_number_argument( ctx, n, args, 1)
                       c2X:mulle_js_number_argument( ctx, n, args, 2)
                       c2Y:mulle_js_number_argument( ctx, n, args, 3)
                         x:mulle_js_number_argument( ctx, n, args, 4)
                         y:mulle_js_number_argument( ctx, n, args, 5)];
   return( JS_UNDEFINED);
}


static JSValue   CGContext_function_quadraticCurveTo( JSContext *ctx, JSValue *this_val, int argc, JSValue *argv)
{
   MulleGraphicsCanvas   *canvas;
   JSValue               *args;
   int                   n;

   n = CGContext_arguments( ctx, this_val, argc, argv, &canvas, &args);
   if( ! canvas)
      return( JS_UNDEFINED);

   [canvas quadraticCurveToCX:mulle_js_number_argument( ctx, n, args, 0)
                          cY:mulle_js_number_argument( ctx, n, args, 1)
                           x:mulle_js_number_argument( ctx, n, args, 2)
                           y:mulle_js_number_argument( ctx, n, args, 3)];
   return( JS_UNDEFINED);
}


static JSValue   CGContext_function_closePath( JSContext *ctx, JSValue *this_val, int argc, JSValue *argv)
{
   MulleGraphicsCanvas   *canvas;
   JSValue               *args;

   CGContext_arguments( ctx, this_val, argc, argv, &canvas, &args);
   if( canvas)
      [canvas closePath];
   return( JS_UNDEFINED);
}


static JSValue   CGContext_function_beginPath( JSContext *ctx, JSValue *this_val, int argc, JSValue *argv)
{
   MulleGraphicsCanvas   *canvas;
   JSValue               *args;

   CGContext_arguments( ctx, this_val, argc, argv, &canvas, &args);
   if( canvas)
      [canvas beginPath];
   return( JS_UNDEFINED);
}


static JSValue   CGContext_function_moveTo( JSContext *ctx, JSValue *this_val, int argc, JSValue *argv)
{
   MulleGraphicsCanvas   *canvas;
   JSValue               *args;
   int                   n;

   n = CGContext_arguments( ctx, this_val, argc, argv, &canvas, &args);
   if( canvas)
      [canvas moveToX:mulle_js_number_argument( ctx, n, args, 0)
                   y:mulle_js_number_argument( ctx, n, args, 1)];
   return( JS_UNDEFINED);
}


static JSValue   CGContext_function_lineTo( JSContext *ctx, JSValue *this_val, int argc, JSValue *argv)
{
   MulleGraphicsCanvas   *canvas;
   JSValue               *args;
   int                   n;

   n = CGContext_arguments( ctx, this_val, argc, argv, &canvas, &args);
   if( canvas)
      [canvas lineToX:mulle_js_number_argument( ctx, n, args, 0)
                   y:mulle_js_number_argument( ctx, n, args, 1)];
   return( JS_UNDEFINED);
}


static JSValue   CGContext_function_fill( JSContext *ctx, JSValue *this_val, int argc, JSValue *argv)
{
   MulleGraphicsCanvas        *canvas;
   MulleGraphicsCanvasPath    *path;
   JSValue                    *args;
   char                       *rule;
   int                         n;
   int                         rule_index;

   n = CGContext_arguments( ctx, this_val, argc, argv, &canvas, &args);
   if( ! canvas)
      return( JS_UNDEFINED);

   path       = n > 0 ? CGPath2D_of_value( ctx, args[ 0]) : NULL;
   rule_index = path ? 1 : 0;
   if( n > rule_index)
   {
      rule = mulle_js_copy_argument( ctx, n, args, rule_index);
      if( rule)
      {
         if( ! strcmp( rule, "nonzero"))
            ;
         else
         {
            if( ! strcmp( rule, "evenodd"))
               mulle_js_type_error( ctx, "evenodd fill rule is not supported");
            else
               mulle_js_type_error( ctx, "invalid fill rule \"%s\"", rule);
            mulle_free( rule);
            return( JS_EXCEPTION);
         }
         mulle_free( rule);
      }
   }

   if( path)
      [canvas fillPath:path];
   else
      [canvas fill];
   return( JS_UNDEFINED);
}


static JSValue   CGContext_function_stroke( JSContext *ctx, JSValue *this_val, int argc, JSValue *argv)
{
   MulleGraphicsCanvas        *canvas;
   MulleGraphicsCanvasPath    *path;
   JSValue                    *args;
   int                         n;

   n = CGContext_arguments( ctx, this_val, argc, argv, &canvas, &args);
   if( canvas)
   {
      path = n > 0 ? CGPath2D_of_value( ctx, args[ 0]) : NULL;
      if( path)
         [canvas strokePath:path];
      else
         [canvas stroke];
   }
   return( JS_UNDEFINED);
}


static JSValue   CGContext_function_isPointInPath( JSContext *ctx, JSValue *this_val, int argc, JSValue *argv)
{
   MulleGraphicsCanvas        *canvas;
   MulleGraphicsCanvasPath    *path;
   JSValue                    *args;
   char                       *rule;
   int                         n;
   int                         rule_index;
   int                         x_index;
   int                         y_index;

   n = CGContext_arguments( ctx, this_val, argc, argv, &canvas, &args);
   if( ! canvas)
      return( JS_NewBool( 0));

   path = n > 0 ? CGPath2D_of_value( ctx, args[ 0]) : NULL;
   if( path)
   {
      x_index    = 1;
      y_index    = 2;
      rule_index = 3;
   }
   else
   {
      path       = [canvas currentPath];
      x_index    = 0;
      y_index    = 1;
      rule_index = 2;
   }

   if( ! path || n <= y_index)
      return( JS_NewBool( 0));

   if( n > rule_index)
   {
      rule = mulle_js_copy_argument( ctx, n, args, rule_index);
      if( rule)
      {
         if( ! strcmp( rule, "nonzero"))
            ;
         else
         {
            if( ! strcmp( rule, "evenodd"))
               mulle_js_type_error( ctx, "evenodd fill rule is not supported");
            else
               mulle_js_type_error( ctx, "invalid fill rule \"%s\"", rule);
            mulle_free( rule);
            return( JS_EXCEPTION);
         }
         mulle_free( rule);
      }
   }

   return( JS_NewBool( [canvas isPointInPath:path
                                          x:mulle_js_number_argument( ctx, n, args, x_index)
                                          y:mulle_js_number_argument( ctx, n, args, y_index)]));
}


static JSValue   CGContext_function_isPointInStroke( JSContext *ctx, JSValue *this_val, int argc, JSValue *argv)
{
   MulleGraphicsCanvas        *canvas;
   MulleGraphicsCanvasPath    *path;
   JSValue                    *args;
   int                         n;
   int                         x_index;
   int                         y_index;

   n = CGContext_arguments( ctx, this_val, argc, argv, &canvas, &args);
   if( ! canvas)
      return( JS_NewBool( 0));

   path = n > 0 ? CGPath2D_of_value( ctx, args[ 0]) : NULL;
   if( path)
   {
      x_index = 1;
      y_index = 2;
   }
   else
   {
      path    = [canvas currentPath];
      x_index = 0;
      y_index = 1;
   }

   if( ! path || n <= y_index)
      return( JS_NewBool( 0));

   return( JS_NewBool( [canvas isPointInStroke:path
                                            x:mulle_js_number_argument( ctx, n, args, x_index)
                                            y:mulle_js_number_argument( ctx, n, args, y_index)]));
}


static JSValue   CGContext_function_rotate( JSContext *ctx, JSValue *this_val, int argc, JSValue *argv)
{
   MulleGraphicsCanvas   *canvas;
   JSValue               *args;
   int                   n;

   n = CGContext_arguments( ctx, this_val, argc, argv, &canvas, &args);
   if( canvas)
      [canvas rotate:mulle_js_number_argument( ctx, n, args, 0)];
   return( JS_UNDEFINED);
}


static JSValue   CGContext_function_skewX( JSContext *ctx, JSValue *this_val, int argc, JSValue *argv)
{
   MulleGraphicsCanvas   *canvas;
   JSValue               *args;
   int                   n;

   n = CGContext_arguments( ctx, this_val, argc, argv, &canvas, &args);
   if( canvas)
      [canvas skewX:mulle_js_number_argument( ctx, n, args, 0)];
   return( JS_UNDEFINED);
}


static JSValue   CGContext_function_skewY( JSContext *ctx, JSValue *this_val, int argc, JSValue *argv)
{
   MulleGraphicsCanvas   *canvas;
   JSValue               *args;
   int                   n;

   n = CGContext_arguments( ctx, this_val, argc, argv, &canvas, &args);
   if( canvas)
      [canvas skewY:mulle_js_number_argument( ctx, n, args, 0)];
   return( JS_UNDEFINED);
}


static JSValue   CGContext_function_scale( JSContext *ctx, JSValue *this_val, int argc, JSValue *argv)
{
   MulleGraphicsCanvas   *canvas;
   JSValue               *args;
   int                   n;

   n = CGContext_arguments( ctx, this_val, argc, argv, &canvas, &args);
   if( canvas)
      [canvas scaleX:mulle_js_number_argument( ctx, n, args, 0)
                  y:mulle_js_number_argument( ctx, n, args, 1)];
   return( JS_UNDEFINED);
}


static JSValue   CGContext_function_translate( JSContext *ctx, JSValue *this_val, int argc, JSValue *argv)
{
   MulleGraphicsCanvas   *canvas;
   JSValue               *args;
   int                   n;

   n = CGContext_arguments( ctx, this_val, argc, argv, &canvas, &args);
   if( canvas)
      [canvas translateX:mulle_js_number_argument( ctx, n, args, 0)
                      y:mulle_js_number_argument( ctx, n, args, 1)];
   return( JS_UNDEFINED);
}


static JSValue   CGContext_function_rect( JSContext *ctx, JSValue *this_val, int argc, JSValue *argv)
{
   MulleGraphicsCanvas   *canvas;
   JSValue               *args;
   CGRect                 rect;
   int                    n;

   n = CGContext_arguments( ctx, this_val, argc, argv, &canvas, &args);
   if( ! canvas)
      return( JS_UNDEFINED);

   rect.origin.x    = mulle_js_number_argument( ctx, n, args, 0);
   rect.origin.y    = mulle_js_number_argument( ctx, n, args, 1);
   rect.size.width  = mulle_js_number_argument( ctx, n, args, 2);
   rect.size.height = mulle_js_number_argument( ctx, n, args, 3);
   [canvas rect:rect];
   return( JS_UNDEFINED);
}


static JSValue   CGContext_function_circle( JSContext *ctx, JSValue *this_val, int argc, JSValue *argv)
{
   MulleGraphicsCanvas   *canvas;
   JSValue               *args;
   int                   n;

   n = CGContext_arguments( ctx, this_val, argc, argv, &canvas, &args);
   if( canvas)
      [canvas circleX:mulle_js_number_argument( ctx, n, args, 0)
                   y:mulle_js_number_argument( ctx, n, args, 1)
              radius:mulle_js_number_argument( ctx, n, args, 2)];
   return( JS_UNDEFINED);
}


static JSValue   CGContext_function_ellipse( JSContext *ctx, JSValue *this_val, int argc, JSValue *argv)
{
   MulleGraphicsCanvas   *canvas;
   JSValue               *args;
   CGFloat                endAngle;
   CGFloat                rotation;
   CGFloat                startAngle;
   CGFloat                x;
   CGFloat                y;
   int                    counterClockwise;
   int                    n;

   n = CGContext_arguments( ctx, this_val, argc, argv, &canvas, &args);
   if( ! canvas)
      return( JS_UNDEFINED);

   x = mulle_js_number_argument( ctx, n, args, 0);
   y = mulle_js_number_argument( ctx, n, args, 1);

   if( n < 7)
   {
      [canvas ellipseX:x
                    y:y
                   rx:mulle_js_number_argument( ctx, n, args, 2)
                   ry:mulle_js_number_argument( ctx, n, args, 3)];
      return( JS_UNDEFINED);
   }

   rotation         = mulle_js_number_argument( ctx, n, args, 4);
   startAngle       = mulle_js_number_argument( ctx, n, args, 5);
   endAngle         = mulle_js_number_argument( ctx, n, args, 6);
   counterClockwise = n > 7 ? mulle_js_boolean_argument( ctx, n, args, 7) : 0;

   [canvas ellipseX:x
                  y:y
                 rx:mulle_js_number_argument( ctx, n, args, 2)
                 ry:mulle_js_number_argument( ctx, n, args, 3)
           rotation:rotation
         startAngle:startAngle
           endAngle:endAngle
   counterClockwise:counterClockwise];
   return( JS_UNDEFINED);
}


static JSValue   CGContext_function_scissor( JSContext *ctx, JSValue *this_val, int argc, JSValue *argv)
{
   MulleGraphicsCanvas   *canvas;
   JSValue               *args;
   CGRect                 rect;
   int                    n;

   n = CGContext_arguments( ctx, this_val, argc, argv, &canvas, &args);
   if( ! canvas)
      return( JS_UNDEFINED);

   rect.origin.x    = mulle_js_number_argument( ctx, n, args, 0);
   rect.origin.y    = mulle_js_number_argument( ctx, n, args, 1);
   rect.size.width  = mulle_js_number_argument( ctx, n, args, 2);
   rect.size.height = mulle_js_number_argument( ctx, n, args, 3);
   [canvas scissor:rect];
   return( JS_UNDEFINED);
}


static JSValue   CGContext_function_intersectScissor( JSContext *ctx, JSValue *this_val, int argc, JSValue *argv)
{
   MulleGraphicsCanvas   *canvas;
   JSValue               *args;
   CGRect                 rect;
   int                    n;

   n = CGContext_arguments( ctx, this_val, argc, argv, &canvas, &args);
   if( ! canvas)
      return( JS_UNDEFINED);

   rect.origin.x    = mulle_js_number_argument( ctx, n, args, 0);
   rect.origin.y    = mulle_js_number_argument( ctx, n, args, 1);
   rect.size.width  = mulle_js_number_argument( ctx, n, args, 2);
   rect.size.height = mulle_js_number_argument( ctx, n, args, 3);
   [canvas intersectScissor:rect];
   return( JS_UNDEFINED);
}


static JSValue   CGContext_function_resetScissor( JSContext *ctx, JSValue *this_val, int argc, JSValue *argv)
{
   MulleGraphicsCanvas   *canvas;
   JSValue               *args;

   CGContext_arguments( ctx, this_val, argc, argv, &canvas, &args);
   if( canvas)
      [canvas resetScissor];
   return( JS_UNDEFINED);
}


static JSValue   CGContext_function_roundRect( JSContext *ctx, JSValue *this_val, int argc, JSValue *argv)
{
   MulleGraphicsCanvas   *canvas;
   JSValue               *args;
   CGRect                 rect;
   double                 radii[ 4];
   int                    n;

   n = CGContext_arguments( ctx, this_val, argc, argv, &canvas, &args);
   if( ! canvas)
      return( JS_UNDEFINED);

   CGContext_radii_argument( ctx, n, args, 4, radii);

   rect.origin.x    = mulle_js_number_argument( ctx, n, args, 0);
   rect.origin.y    = mulle_js_number_argument( ctx, n, args, 1);
   rect.size.width  = mulle_js_number_argument( ctx, n, args, 2);
   rect.size.height = mulle_js_number_argument( ctx, n, args, 3);
   [canvas roundRectVarying:rect
                    topLeft:radii[ 0]
                   topRight:radii[ 1]
                bottomRight:radii[ 2]
                 bottomLeft:radii[ 3]];
   return( JS_UNDEFINED);
}


static JSValue   CGContext_function_roundRectVarying( JSContext *ctx, JSValue *this_val, int argc, JSValue *argv)
{
   MulleGraphicsCanvas   *canvas;
   JSValue               *args;
   CGRect                 rect;
   int                    n;

   n = CGContext_arguments( ctx, this_val, argc, argv, &canvas, &args);
   if( ! canvas)
      return( JS_UNDEFINED);

   rect.origin.x    = mulle_js_number_argument( ctx, n, args, 0);
   rect.origin.y    = mulle_js_number_argument( ctx, n, args, 1);
   rect.size.width  = mulle_js_number_argument( ctx, n, args, 2);
   rect.size.height = mulle_js_number_argument( ctx, n, args, 3);
   [canvas roundRectVarying:rect
                    topLeft:mulle_js_number_argument( ctx, n, args, 4)
                   topRight:mulle_js_number_argument( ctx, n, args, 5)
                bottomRight:mulle_js_number_argument( ctx, n, args, 6)
                 bottomLeft:mulle_js_number_argument( ctx, n, args, 7)];
   return( JS_UNDEFINED);
}


static JSValue   CGContext_function_clearRect( JSContext *ctx, JSValue *this_val, int argc, JSValue *argv)
{
   MulleGraphicsCanvas   *canvas;
   JSValue               *args;
   CGRect                 rect;
   int                    n;

   n = CGContext_arguments( ctx, this_val, argc, argv, &canvas, &args);
   if( ! canvas)
      return( JS_UNDEFINED);

   rect.origin.x    = mulle_js_number_argument( ctx, n, args, 0);
   rect.origin.y    = mulle_js_number_argument( ctx, n, args, 1);
   rect.size.width  = mulle_js_number_argument( ctx, n, args, 2);
   rect.size.height = mulle_js_number_argument( ctx, n, args, 3);

   [canvas setBackgroundColor:getBackgroundColor( ctx)];
   [canvas clearRect:rect];
   return( JS_UNDEFINED);
}


static JSValue   CGContext_function_drawImage( JSContext *ctx, JSValue *this_val, int argc, JSValue *argv)
{
   MulleGraphicsCanvas       *canvas;
   struct mulle_js_cgimage    image;
   JSValue                   *args;
   CGRect                     src;
   CGRect                     dst;
   int                        n;

   n = CGContext_arguments( ctx, this_val, argc, argv, &canvas, &args);
   if( ! canvas)
      return( JS_UNDEFINED);

   if( ! mulle_js_cgimage_of( ctx, n > 0 ? args[ 0] : JS_UNDEFINED, &image))
      return( JS_UNDEFINED);

   src.origin.x    = 0;
   src.origin.y    = 0;
   src.size.width  = image.width;
   src.size.height = image.height;

   dst.size        = src.size;

   dst.origin.x    = mulle_js_int_argument( ctx, n, args, 1);
   dst.origin.y    = mulle_js_int_argument( ctx, n, args, 2);

   if( mulle_js_has_argument( n, 3))
   {
      dst.size.width  = mulle_js_int_argument( ctx, n, args, 3);
      dst.size.height = mulle_js_int_argument( ctx, n, args, 4);

      if( mulle_js_has_argument( n, 5))
      {
         src             = dst;
         dst.origin.x    = mulle_js_int_argument( ctx, n, args, 5);
         dst.origin.y    = mulle_js_int_argument( ctx, n, args, 6);

         if( mulle_js_has_argument( n, 7))
         {
            dst.size.width  = mulle_js_int_argument( ctx, n, args, 7);
            dst.size.height = mulle_js_int_argument( ctx, n, args, 8);
         }
      }
   }

   [canvas drawImageTexture:(CGTextureID) image.handle
                imageWidth:image.width
               imageHeight:image.height
                 sourceRect:src
            destinationRect:dst];
   return( JS_UNDEFINED);
}


static JSValue   CGContext_function_fillRect( JSContext *ctx, JSValue *this_val, int argc, JSValue *argv)
{
   MulleGraphicsCanvas   *canvas;
   JSValue               *args;
   CGRect                 rect;
   int                    n;

   n = CGContext_arguments( ctx, this_val, argc, argv, &canvas, &args);
   if( ! canvas)
      return( JS_UNDEFINED);

   rect.origin.x    = mulle_js_number_argument( ctx, n, args, 0);
   rect.origin.y    = mulle_js_number_argument( ctx, n, args, 1);
   rect.size.width  = mulle_js_number_argument( ctx, n, args, 2);
   rect.size.height = mulle_js_number_argument( ctx, n, args, 3);
   [canvas fillRect:rect];
   return( JS_UNDEFINED);
}


static JSValue   CGContext_function_strokeRect( JSContext *ctx, JSValue *this_val, int argc, JSValue *argv)
{
   MulleGraphicsCanvas   *canvas;
   JSValue               *args;
   CGRect                 rect;
   int                    n;

   n = CGContext_arguments( ctx, this_val, argc, argv, &canvas, &args);
   if( ! canvas)
      return( JS_UNDEFINED);

   rect.origin.x    = mulle_js_number_argument( ctx, n, args, 0);
   rect.origin.y    = mulle_js_number_argument( ctx, n, args, 1);
   rect.size.width  = mulle_js_number_argument( ctx, n, args, 2);
   rect.size.height = mulle_js_number_argument( ctx, n, args, 3);
   [canvas strokeRect:rect];
   return( JS_UNDEFINED);
}


static JSValue   CGContext_function_fillText( JSContext *ctx, JSValue *this_val, int argc, JSValue *argv)
{
   MulleGraphicsCanvas   *canvas;
   JSValue               *args;
   char                  *text;
   float                  x, y;
   int                    n;

   n = CGContext_arguments( ctx, this_val, argc, argv, &canvas, &args);
   if( ! canvas)
      return( JS_UNDEFINED);

   x = mulle_js_number_argument( ctx, n, args, 1);
   y = mulle_js_number_argument( ctx, n, args, 2);

   text = mulle_js_copy_argument( ctx, n, args, 0);
   if( text)
   {
      [canvas fillTextUTF8String:text
                               x:x
                               y:y];
      mulle_free( text);
   }
   return( JS_UNDEFINED);
}


static JSValue   CGContext_function_text( JSContext *ctx, JSValue *this_val, int argc, JSValue *argv)
{
   MulleGraphicsCanvas   *canvas;
   JSValue               *args;
   char                  *text;
   float                  x, y;
   int                    n;

   n = CGContext_arguments( ctx, this_val, argc, argv, &canvas, &args);
   if( ! canvas)
      return( JS_UNDEFINED);

   x = mulle_js_number_argument( ctx, n, args, 0);
   y = mulle_js_number_argument( ctx, n, args, 1);

   text = mulle_js_copy_argument( ctx, n, args, 2);
   if( text)
   {
      [canvas textUTF8String:text
                           x:x
                           y:y];
      mulle_free( text);
   }
   return( JS_UNDEFINED);
}


static JSValue   CGContext_function_textBox( JSContext *ctx, JSValue *this_val, int argc, JSValue *argv)
{
   MulleGraphicsCanvas   *canvas;
   JSValue               *args;
   char                  *text;
   float                  x, y, w;
   int                    n;

   n = CGContext_arguments( ctx, this_val, argc, argv, &canvas, &args);
   if( ! canvas)
      return( JS_UNDEFINED);

   x = mulle_js_number_argument( ctx, n, args, 0);
   y = mulle_js_number_argument( ctx, n, args, 1);
   w = mulle_js_number_argument( ctx, n, args, 2);

   text = mulle_js_copy_argument( ctx, n, args, 3);
   if( text)
   {
      [canvas textBoxUTF8String:text
                              x:x
                              y:y
                          width:w];
      mulle_free( text);
   }
   return( JS_UNDEFINED);
}


static JSValue   CGContext_function_measureText( JSContext *ctx, JSValue *this_val, int argc, JSValue *argv)
{
   MulleGraphicsCanvas   *canvas;
   JSValue               *args;
   JSGCRef                object_ref;
   JSValue                object;
   char                  *text;
   CGRect                 bounds;
   int                    n;

   n = CGContext_arguments( ctx, this_val, argc, argv, &canvas, &args);
   if( ! canvas)
      return( JS_UNDEFINED);

   text = mulle_js_copy_argument( ctx, n, args, 0);
   if( ! text)
      return( JS_UNDEFINED);

   bounds = [canvas textBoundsForUTF8String:text];
   mulle_free( text);

   JS_AddGCRef( ctx, &object_ref);
   object_ref.val = JS_NewObject( ctx);
   if( ! JS_IsException( object_ref.val))
      mulle_js_set_number_property( ctx, object_ref.val, "width", bounds.size.width);

   object = object_ref.val;
   JS_DeleteGCRef( ctx, &object_ref);
   return( object);
}


static JSValue   CGContext_new_image_data_array( JSContext *ctx, size_t length)
{
   JSGCRef   arg_ref;
   JSGCRef   ctor_ref;
   JSGCRef   this_ref;
   JSValue   result;

   JS_AddGCRef( ctx, &arg_ref);
   JS_AddGCRef( ctx, &ctor_ref);
   JS_AddGCRef( ctx, &this_ref);

   ctor_ref.val = mulle_js_lookup_global( ctx, "Uint8ClampedArray");
   arg_ref.val  = length <= INT32_MAX ? JS_NewInt32( ctx, (int32_t) length)
                                      : JS_NewFloat64( ctx, (double) length);
   this_ref.val = JS_UNDEFINED;

   if( JS_IsException( ctor_ref.val) ||
       JS_IsUndefined( ctor_ref.val) ||
       JS_IsNull( ctor_ref.val) ||
       JS_IsException( arg_ref.val))
      result = JS_UNDEFINED;
   else
   {
      if( JS_StackCheck( ctx, 4))
         result = JS_EXCEPTION;
      else
      {
         JS_PushArg( ctx, arg_ref.val);
         JS_PushArg( ctx, ctor_ref.val);
         JS_PushArg( ctx, this_ref.val);
         result = JS_Call( ctx, 1 | FRAME_CF_CTOR);
      }
   }

   JS_DeleteGCRef( ctx, &this_ref);
   JS_DeleteGCRef( ctx, &ctor_ref);
   JS_DeleteGCRef( ctx, &arg_ref);
   return( result);
}


static JSValue   CGContext_function_getImageData( JSContext *ctx, JSValue *this_val, int argc, JSValue *argv)
{
   MulleGraphicsCanvas   *canvas;
   JSValue               *args;
   JSValue                object;
   JSGCRef                object_ref;
   JSGCRef                data_ref;
   struct CGBitmap        bitmap;
   unsigned char         *bytes;
   unsigned char         *src;
   CGPixelRect            rect;
   NSInteger              stride;
   size_t                 col;
   size_t                 dstIndex;
   size_t                 length;
   size_t                 row;
   size_t                 rowBytes;
   int                    bottom;
   int                    canvasHeight;
   int                    canvasWidth;
   int                    h;
   int                    left;
   int                    n;
   int                    right;
   int                    top;
   int                    w;
   int                    x;
   int                    y;

   n = CGContext_arguments( ctx, this_val, argc, argv, &canvas, &args);
   if( ! canvas)
      return( JS_UNDEFINED);

   x = mulle_js_int_argument( ctx, n, args, 0);
   y = mulle_js_int_argument( ctx, n, args, 1);
   w = mulle_js_int_argument( ctx, n, args, 2);
   h = mulle_js_int_argument( ctx, n, args, 3);
   if( w < 1 || h < 1)
      return( JS_UNDEFINED);

   length = (size_t) w * (size_t) h * 4;

   JS_AddGCRef( ctx, &data_ref);
   data_ref.val = CGContext_new_image_data_array( ctx, length);
   if( JS_IsException( data_ref.val) ||
       JS_IsUndefined( data_ref.val) ||
       JS_IsNull( data_ref.val))
   {
      JS_DeleteGCRef( ctx, &data_ref);
      return( JS_UNDEFINED);
   }

   canvasWidth  = (int) [canvas width];
   canvasHeight = (int) [canvas height];

   left   = x < 0 ? 0 : x;
   top    = y < 0 ? 0 : y;
   right  = x + w > canvasWidth  ? canvasWidth  : x + w;
   bottom = y + h > canvasHeight ? canvasHeight : y + h;

   if( left < right && top < bottom)
   {
      rect.origin.x    = left;
      rect.origin.y    = top;
      rect.size.width  = right - left;
      rect.size.height = bottom - top;

      bitmap = [canvas imageDataForRect:rect];
      if( ! CGBitmapIsNull( bitmap))
      {
         bytes    = bitmap.bytes;
         stride   = bitmap.info.stride;
         rowBytes = (size_t) bitmap.info.size.width * 4;

         for( row = 0; row < (size_t) bitmap.info.size.height; row++)
         {
            src      = bytes + row * (size_t) stride;
            dstIndex = (((size_t) (top - y) + row) * (size_t) w +
                        (size_t) (left - x)) * 4;
            for( col = 0; col < rowBytes; col++)
               JS_SetPropertyUint32( ctx, data_ref.val,
                                     (uint32_t) (dstIndex + col),
                                     JS_NewInt32( ctx, (int32_t) src[ col]));
         }
         CGBitmapDone( bitmap);
      }
   }

   JS_AddGCRef( ctx, &object_ref);
   object_ref.val = JS_NewObject( ctx);
   if( ! JS_IsException( object_ref.val))
   {
      mulle_js_set_number_property( ctx, object_ref.val, "width", w);
      mulle_js_set_number_property( ctx, object_ref.val, "height", h);
      JS_SetPropertyStr( ctx, object_ref.val, "data", data_ref.val);
   }

   object = object_ref.val;
   JS_DeleteGCRef( ctx, &object_ref);
   JS_DeleteGCRef( ctx, &data_ref);
   return( object);
}


static JSValue   CGContext_function_createImageData( JSContext *ctx, JSValue *this_val, int argc, JSValue *argv)
{
   MulleGraphicsCanvas   *canvas;
   JSValue               *args;
   JSValue                object;
   JSValue                source;
   JSGCRef                data_ref;
   JSGCRef                object_ref;
   JSGCRef                sourceData_ref;
   JSGCRef                value_ref;
   size_t                 i;
   size_t                 length;
   int                    h;
   int                    n;
   int                    w;

   n = CGContext_arguments( ctx, this_val, argc, argv, &canvas, &args);
   if( ! canvas)
      return( JS_UNDEFINED);

   source = JS_UNDEFINED;
   if( n == 1)
   {
      source = args[ 0];
      w = (int) mulle_js_number_property( ctx, source, "width");
      h = (int) mulle_js_number_property( ctx, source, "height");
   }
   else
   {
      w = mulle_js_int_argument( ctx, n, args, 0);
      h = mulle_js_int_argument( ctx, n, args, 1);
   }

   if( w < 1 || h < 1)
      return( JS_UNDEFINED);

   length = (size_t) w * (size_t) h * 4;

   JS_AddGCRef( ctx, &data_ref);
   data_ref.val = CGContext_new_image_data_array( ctx, length);
   if( JS_IsException( data_ref.val) ||
       JS_IsUndefined( data_ref.val) ||
       JS_IsNull( data_ref.val))
   {
      JS_DeleteGCRef( ctx, &data_ref);
      return( JS_UNDEFINED);
   }

   if( ! JS_IsUndefined( source))
   {
      JS_AddGCRef( ctx, &sourceData_ref);
      sourceData_ref.val = JS_GetPropertyStr( ctx, source, "data");
      if( ! JS_IsException( sourceData_ref.val) &&
          ! JS_IsUndefined( sourceData_ref.val) &&
          ! JS_IsNull( sourceData_ref.val))
      {
         JS_AddGCRef( ctx, &value_ref);
         for( i = 0; i < length; i++)
         {
            value_ref.val = JS_GetPropertyUint32( ctx, sourceData_ref.val,
                                                  (uint32_t) i);
            if( ! JS_IsException( value_ref.val) &&
                ! JS_IsUndefined( value_ref.val))
               JS_SetPropertyUint32( ctx, data_ref.val, (uint32_t) i,
                                     value_ref.val);
         }
         JS_DeleteGCRef( ctx, &value_ref);
      }
      JS_DeleteGCRef( ctx, &sourceData_ref);
   }

   JS_AddGCRef( ctx, &object_ref);
   object_ref.val = JS_NewObject( ctx);
   if( ! JS_IsException( object_ref.val))
   {
      mulle_js_set_number_property( ctx, object_ref.val, "width", w);
      mulle_js_set_number_property( ctx, object_ref.val, "height", h);
      JS_SetPropertyStr( ctx, object_ref.val, "data", data_ref.val);
   }

   object = object_ref.val;
   JS_DeleteGCRef( ctx, &object_ref);
   JS_DeleteGCRef( ctx, &data_ref);
   return( object);
}


static JSValue   CGContext_function_getContextAttributes( JSContext *ctx, JSValue *this_val, int argc, JSValue *argv)
{
   MulleGraphicsCanvas   *canvas;
   JSValue               *args;
   JSValue                object;
   JSGCRef                object_ref;

   CGContext_arguments( ctx, this_val, argc, argv, &canvas, &args);
   if( ! canvas)
      return( JS_UNDEFINED);

   JS_AddGCRef( ctx, &object_ref);
   object_ref.val = JS_NewObject( ctx);
   if( ! JS_IsException( object_ref.val))
   {
      JS_SetPropertyStr( ctx, object_ref.val, "alpha", JS_NewBool( 1));
      JS_SetPropertyStr( ctx, object_ref.val, "desynchronized", JS_NewBool( 0));
      JS_SetPropertyStr( ctx, object_ref.val, "willReadFrequently", JS_NewBool( 0));
      JS_SetPropertyStr( ctx, object_ref.val, "colorSpace", JS_NewString( ctx, "srgb"));
   }

   object = object_ref.val;
   JS_DeleteGCRef( ctx, &object_ref);
   return( object);
}


static JSValue   CGContext_function_isContextLost( JSContext *ctx, JSValue *this_val, int argc, JSValue *argv)
{
   MulleGraphicsCanvas   *canvas;
   JSValue               *args;

   CGContext_arguments( ctx, this_val, argc, argv, &canvas, &args);
   return( JS_NewBool( 0));
}


static JSValue   CGContext_function_putImageData( JSContext *ctx, JSValue *this_val, int argc, JSValue *argv)
{
   MulleGraphicsCanvas   *canvas;
   JSValue               *args;
   JSValue                image;
   JSGCRef                data_ref;
   JSValue                number;
   unsigned char         *bytes;
   int                    n;
   int                    dx, dy;
   int                    w, h;
   int                    x, y, dw, dh;
   size_t                 length;
   size_t                 i;
   double                 value;

   n = CGContext_arguments( ctx, this_val, argc, argv, &canvas, &args);
   if( ! canvas)
      return( JS_UNDEFINED);

   image = n > 0 ? args[ 0] : JS_UNDEFINED;

   w = (int) mulle_js_number_property( ctx, image, "width");
   h = (int) mulle_js_number_property( ctx, image, "height");
   if( w < 1 || h < 1)
      return( JS_UNDEFINED);

   dx = mulle_js_int_argument( ctx, n, args, 1);
   dy = mulle_js_int_argument( ctx, n, args, 2);

   x  = 0;
   y  = 0;
   dw = w;
   dh = h;
   if( n >= 7)
   {
      x  = mulle_js_int_argument( ctx, n, args, 3);
      y  = mulle_js_int_argument( ctx, n, args, 4);
      dw = mulle_js_int_argument( ctx, n, args, 5);
      dh = mulle_js_int_argument( ctx, n, args, 6);

      if( x < 0)
      {
         dw += x;
         x  = 0;
      }
      if( y < 0)
      {
         dh += y;
         y  = 0;
      }
      if( x + dw > w)
         dw = w - x;
      if( y + dh > h)
         dh = h - y;
   }
   if( dw < 1 || dh < 1)
      return( JS_UNDEFINED);

   JS_AddGCRef( ctx, &data_ref);
   data_ref.val = JS_GetPropertyStr( ctx, image, "data");
   if( JS_IsUndefined( data_ref.val) || JS_IsException( data_ref.val))
   {
      JS_DeleteGCRef( ctx, &data_ref);
      return( JS_UNDEFINED);
   }

   length = (size_t) w * (size_t) h * 4;
   bytes  = malloc( length);
   if( ! bytes)
   {
      JS_DeleteGCRef( ctx, &data_ref);
      return( JS_UNDEFINED);
   }

   for( i = 0; i < length; i++)
   {
      number = JS_GetPropertyUint32( ctx, data_ref.val, (uint32_t) i);
      value  = 0.0;
      if( ! JS_IsException( number) &&
          ! JS_IsUndefined( number) &&
          JS_ToNumber( ctx, &value, number))
         value = 0.0;

      if( value < 0.0)
         value = 0.0;
      if( value > 255.0)
         value = 255.0;
      bytes[ i] = (unsigned char) value;
   }

   [canvas putImageDataBytes:bytes
                       width:w
                      height:h
                           x:dx
                           y:dy
                      dirtyX:x
                      dirtyY:y
                  dirtyWidth:dw
                 dirtyHeight:dh];
   free( bytes);
   JS_DeleteGCRef( ctx, &data_ref);
   return( JS_UNDEFINED);
}


static JSValue   CGContext_setter_GlobalAlpha( JSContext *ctx, JSValue *this_val, int argc, JSValue *argv)
{
   MulleGraphicsCanvas   *canvas;
   CGFloat                value;

   canvas = CGContext_of_property( ctx, this_val);
   if( canvas)
   {
      value = mulle_js_number_argument( ctx, argc, argv, 0);
      if( ! isfinite( value))
         return( JS_UNDEFINED);
      if( value < 0.0)
         value = 0.0;
      else
         if( value > 1.0)
            value = 1.0;
      [canvas setGlobalAlpha:value];
      CGContext_state_set_number( ctx, *this_val, "globalAlpha", value);
   }
   return( JS_UNDEFINED);
}


static JSValue   CGContext_setter_GlobalCompositeOperation( JSContext *ctx, JSValue *this_val, int argc, JSValue *argv)
{
   MulleGraphicsCanvas   *canvas;
   char                  *s;

   canvas = CGContext_of_property( ctx, this_val);
   if( ! canvas)
      return( JS_UNDEFINED);

   s = mulle_js_copy_argument( ctx, argc, argv, 0);
   if( s)
   {
      [canvas setGlobalCompositeOperationUTF8String:s];
      CGContext_state_set_string( ctx, *this_val,
                                  "globalCompositeOperation", s);
      mulle_free( s);
   }
   return( JS_UNDEFINED);
}


static JSValue   CGContext_setter_LineCap( JSContext *ctx, JSValue *this_val, int argc, JSValue *argv)
{
   MulleGraphicsCanvas   *canvas;
   char                  *s;

   canvas = CGContext_of_property( ctx, this_val);
   if( ! canvas)
      return( JS_UNDEFINED);

   s = mulle_js_copy_argument( ctx, argc, argv, 0);
   if( s)
   {
      if( ! strcmp( s, "butt") || ! strcmp( s, "round") || ! strcmp( s, "square"))
      {
         [canvas setLineCapUTF8String:s];
         CGContext_state_set_string( ctx, *this_val, "lineCap", s);
      }
      mulle_free( s);
   }
   return( JS_UNDEFINED);
}


static JSValue   CGContext_setter_LineJoin( JSContext *ctx, JSValue *this_val, int argc, JSValue *argv)
{
   MulleGraphicsCanvas   *canvas;
   char                  *s;

   canvas = CGContext_of_property( ctx, this_val);
   if( ! canvas)
      return( JS_UNDEFINED);

   s = mulle_js_copy_argument( ctx, argc, argv, 0);
   if( s)
   {
      if( ! strcmp( s, "miter") || ! strcmp( s, "round") || ! strcmp( s, "bevel"))
      {
         [canvas setLineJoinUTF8String:s];
         CGContext_state_set_string( ctx, *this_val, "lineJoin", s);
      }
      mulle_free( s);
   }
   return( JS_UNDEFINED);
}


static JSValue   CGContext_setter_LineWidth( JSContext *ctx, JSValue *this_val, int argc, JSValue *argv)
{
   MulleGraphicsCanvas   *canvas;
   CGFloat                value;

   canvas = CGContext_of_property( ctx, this_val);
   if( canvas)
   {
      value = mulle_js_number_argument( ctx, argc, argv, 0);
      if( value > 0.0 && isfinite( value))
      {
         [canvas setLineWidth:value];
         CGContext_state_set_number( ctx, *this_val, "lineWidth", value);
      }
   }
   return( JS_UNDEFINED);
}


static JSValue   CGContext_setter_MiterLimit( JSContext *ctx, JSValue *this_val, int argc, JSValue *argv)
{
   MulleGraphicsCanvas   *canvas;
   CGFloat                value;

   canvas = CGContext_of_property( ctx, this_val);
   if( canvas)
   {
      value = mulle_js_number_argument( ctx, argc, argv, 0);
      if( value > 0.0 && isfinite( value))
      {
         [canvas setMiterLimit:value];
         CGContext_state_set_number( ctx, *this_val, "miterLimit", value);
      }
   }
   return( JS_UNDEFINED);
}


static JSValue   CGContext_setter_FillStyle( JSContext *ctx, JSValue *this_val, int argc, JSValue *argv)
{
   MulleGraphicsCanvas        *canvas;
   MulleGraphicsCanvasPaint   *paint;
   char                       *style;
   JSValue                     value;

   canvas = CGContext_of_property( ctx, this_val);
   if( ! canvas)
      return( JS_UNDEFINED);

   value = argc > 0 ? argv[ 0] : JS_UNDEFINED;
   style = mulle_js_copy_argument( ctx, argc, argv, 0);
   if( ! style)
   {
      paint = CGPaint_native( ctx, value);
      if( paint)
      {
         [canvas setFillPaint:paint];
         CGContext_state_set( ctx, *this_val, "fillStyle", value);
      }
      return( JS_UNDEFINED);
   }

   [canvas setFillStyleUTF8String:style];
   CGContext_state_set_string( ctx, *this_val, "fillStyle", style);
   mulle_free( style);
   return( JS_UNDEFINED);
}


static JSValue   CGContext_setter_Font( JSContext *ctx, JSValue *this_val, int argc, JSValue *argv)
{
   MulleGraphicsCanvas   *canvas;
   char                  *name;

   canvas = CGContext_of_property( ctx, this_val);
   if( ! canvas)
      return( JS_UNDEFINED);

   name = mulle_js_copy_argument( ctx, argc, argv, 0);
   if( name)
   {
      [canvas setFontUTF8String:name];
      CGContext_state_set_string( ctx, *this_val, "font", name);
      mulle_free( name);
   }
   return( JS_UNDEFINED);
}


static JSValue   CGContext_setter_StrokeStyle( JSContext *ctx, JSValue *this_val, int argc, JSValue *argv)
{
   MulleGraphicsCanvas        *canvas;
   MulleGraphicsCanvasPaint   *paint;
   char                       *style;
   JSValue                     value;

   canvas = CGContext_of_property( ctx, this_val);
   if( ! canvas)
      return( JS_UNDEFINED);

   value = argc > 0 ? argv[ 0] : JS_UNDEFINED;
   style = mulle_js_copy_argument( ctx, argc, argv, 0);
   if( style)
   {
      [canvas setStrokeStyleUTF8String:style];
      CGContext_state_set_string( ctx, *this_val, "strokeStyle", style);
      mulle_free( style);
      return( JS_UNDEFINED);
   }

   paint = CGPaint_native( ctx, value);
   if( paint)
   {
      [canvas setStrokePaint:paint];
      CGContext_state_set( ctx, *this_val, "strokeStyle", value);
   }
   return( JS_UNDEFINED);
}


static JSValue   CGContext_setter_TextAlign( JSContext *ctx, JSValue *this_val, int argc, JSValue *argv)
{
   MulleGraphicsCanvas   *canvas;
   char                  *s;

   canvas = CGContext_of_property( ctx, this_val);
   if( ! canvas)
      return( JS_UNDEFINED);

   s = mulle_js_copy_argument( ctx, argc, argv, 0);
   if( s)
   {
      if( ! strcmp( s, "start") || ! strcmp( s, "end") ||
          ! strcmp( s, "left") || ! strcmp( s, "right") ||
          ! strcmp( s, "center"))
      {
         [canvas setTextAlignUTF8String:s];
         CGContext_state_set_string( ctx, *this_val, "textAlign", s);
      }
      mulle_free( s);
   }
   return( JS_UNDEFINED);
}


static JSValue   CGContext_setter_TextBaseline( JSContext *ctx, JSValue *this_val, int argc, JSValue *argv)
{
   MulleGraphicsCanvas   *canvas;
   char                  *s;

   canvas = CGContext_of_property( ctx, this_val);
   if( ! canvas)
      return( JS_UNDEFINED);

   s = mulle_js_copy_argument( ctx, argc, argv, 0);
   if( s)
   {
      if( ! strcmp( s, "top") || ! strcmp( s, "hanging") ||
          ! strcmp( s, "middle") || ! strcmp( s, "alphabetic") ||
          ! strcmp( s, "ideographic") || ! strcmp( s, "bottom"))
      {
         [canvas setTextBaselineUTF8String:s];
         CGContext_state_set_string( ctx, *this_val, "textBaseline", s);
      }
      mulle_free( s);
   }
   return( JS_UNDEFINED);
}


static JSValue   CGContext_function_setStrokeColor( JSContext *ctx, JSValue *this_val, int argc, JSValue *argv)
{
   MulleGraphicsCanvas   *canvas;
   JSValue               *args;
   CGColor                color;
   int                    n;

   n = CGContext_arguments( ctx, this_val, argc, argv, &canvas, &args);
   if( canvas && mulle_js_cgcolor_of( ctx, n > 0 ? args[ 0] : JS_UNDEFINED, &color))
      [canvas setStrokeColor:color];
   return( JS_UNDEFINED);
}


static JSValue   CGContext_function_setStrokePaint( JSContext *ctx, JSValue *this_val, int argc, JSValue *argv)
{
   MulleGraphicsCanvas        *canvas;
   MulleGraphicsCanvasPaint   *paint;
   JSValue                    *args;
   int                         n;

   n = CGContext_arguments( ctx, this_val, argc, argv, &canvas, &args);
   if( canvas)
   {
      paint = CGPaint_native( ctx, n > 0 ? args[ 0] : JS_UNDEFINED);
      if( paint)
         [canvas setStrokePaint:paint];
   }
   return( JS_UNDEFINED);
}


static JSValue   CGContext_function_setFillPaint( JSContext *ctx, JSValue *this_val, int argc, JSValue *argv)
{
   MulleGraphicsCanvas        *canvas;
   MulleGraphicsCanvasPaint   *paint;
   JSValue                    *args;
   int                         n;

   n = CGContext_arguments( ctx, this_val, argc, argv, &canvas, &args);
   if( canvas)
   {
      paint = CGPaint_native( ctx, n > 0 ? args[ 0] : JS_UNDEFINED);
      if( paint)
         [canvas setFillPaint:paint];
   }
   return( JS_UNDEFINED);
}


static JSValue   CGContext_function_setTextColor( JSContext *ctx, JSValue *this_val, int argc, JSValue *argv)
{
   MulleGraphicsCanvas   *canvas;
   JSValue               *args;
   CGColor                textColor;
   CGColor                backgroundColor;
   int                    n;

   n = CGContext_arguments( ctx, this_val, argc, argv, &canvas, &args);
   if( ! canvas)
      return( JS_UNDEFINED);

   if( ! mulle_js_cgcolor_of( ctx, n > 0 ? args[ 0] : JS_UNDEFINED, &textColor) ||
       ! mulle_js_cgcolor_of( ctx, n > 1 ? args[ 1] : JS_UNDEFINED, &backgroundColor))
      return( JS_UNDEFINED);

   [canvas setTextColor:textColor
         backgroundColor:backgroundColor];
   return( JS_UNDEFINED);
}


static JSValue   CGContext_function_setFontFace( JSContext *ctx, JSValue *this_val, int argc, JSValue *argv)
{
   MulleGraphicsCanvas   *canvas;
   JSValue               *args;
   char                  *name;
   int                    n;

   n = CGContext_arguments( ctx, this_val, argc, argv, &canvas, &args);
   if( ! canvas)
      return( JS_UNDEFINED);

   name = mulle_js_copy_argument( ctx, n, args, 0);
   if( name)
   {
      [canvas setFontFaceUTF8String:name];
      mulle_free( name);
   }
   return( JS_UNDEFINED);
}


static JSValue   CGContext_function_setFontSize( JSContext *ctx, JSValue *this_val, int argc, JSValue *argv)
{
   MulleGraphicsCanvas   *canvas;
   JSValue               *args;
   int                    n;

   n = CGContext_arguments( ctx, this_val, argc, argv, &canvas, &args);
   if( canvas)
      [canvas setFontSize:mulle_js_number_argument( ctx, n, args, 0)];
   return( JS_UNDEFINED);
}


static JSValue   CGContext_function_setFillColor( JSContext *ctx, JSValue *this_val, int argc, JSValue *argv)
{
   MulleGraphicsCanvas   *canvas;
   JSValue               *args;
   CGColor                color;
   int                    n;

   n = CGContext_arguments( ctx, this_val, argc, argv, &canvas, &args);
   if( canvas && mulle_js_cgcolor_of( ctx, n > 0 ? args[ 0] : JS_UNDEFINED, &color))
      [canvas setFillColor:color];
   return( JS_UNDEFINED);
}


static JSValue   CGContext_function_setLineCap( JSContext *ctx, JSValue *this_val, int argc, JSValue *argv)
{
   MulleGraphicsCanvas   *canvas;
   JSValue               *args;
   int                    n;

   n = CGContext_arguments( ctx, this_val, argc, argv, &canvas, &args);
   if( canvas)
      [canvas setLineCapValue:mulle_js_int_argument( ctx, n, args, 0)];
   return( JS_UNDEFINED);
}


static JSValue   CGContext_function_setFontBlur( JSContext *ctx, JSValue *this_val, int argc, JSValue *argv)
{
   MulleGraphicsCanvas   *canvas;
   JSValue               *args;
   int                    n;

   n = CGContext_arguments( ctx, this_val, argc, argv, &canvas, &args);
   if( canvas)
      [canvas setFontBlur:mulle_js_number_argument( ctx, n, args, 0)];
   return( JS_UNDEFINED);
}


static JSValue   CGContext_function_setTextLetterSpacing( JSContext *ctx, JSValue *this_val, int argc, JSValue *argv)
{
   MulleGraphicsCanvas   *canvas;
   JSValue               *args;
   int                    n;

   n = CGContext_arguments( ctx, this_val, argc, argv, &canvas, &args);
   if( canvas)
      [canvas setTextLetterSpacing:mulle_js_number_argument( ctx, n, args, 0)];
   return( JS_UNDEFINED);
}


static JSValue   CGContext_function_setTextLineHeight( JSContext *ctx, JSValue *this_val, int argc, JSValue *argv)
{
   MulleGraphicsCanvas   *canvas;
   JSValue               *args;
   int                    n;

   n = CGContext_arguments( ctx, this_val, argc, argv, &canvas, &args);
   if( canvas)
      [canvas setTextLineHeight:mulle_js_number_argument( ctx, n, args, 0)];
   return( JS_UNDEFINED);
}


static JSValue   CGContext_function_setTextAlign( JSContext *ctx, JSValue *this_val, int argc, JSValue *argv)
{
   MulleGraphicsCanvas   *canvas;
   JSValue               *args;
   int                    n;

   n = CGContext_arguments( ctx, this_val, argc, argv, &canvas, &args);
   if( canvas)
      [canvas setTextAlignmentValue:mulle_js_int_argument( ctx, n, args, 0)];
   return( JS_UNDEFINED);
}


static JSValue   CGContext_function_setFontFaceId( JSContext *ctx, JSValue *this_val, int argc, JSValue *argv)
{
   MulleGraphicsCanvas   *canvas;
   JSValue               *args;
   int                    n;

   n = CGContext_arguments( ctx, this_val, argc, argv, &canvas, &args);
   if( canvas)
      [canvas setFontFaceId:mulle_js_int_argument( ctx, n, args, 0)];
   return( JS_UNDEFINED);
}


static JSValue   CGContext_function_setPathWinding( JSContext *ctx, JSValue *this_val, int argc, JSValue *argv)
{
   MulleGraphicsCanvas   *canvas;
   JSValue               *args;
   int                    n;

   n = CGContext_arguments( ctx, this_val, argc, argv, &canvas, &args);
   if( canvas)
      [canvas setPathWindingValue:mulle_js_int_argument( ctx, n, args, 0)];
   return( JS_UNDEFINED);
}


static JSValue   CGContext_function_setMiterLimit( JSContext *ctx, JSValue *this_val, int argc, JSValue *argv)
{
   MulleGraphicsCanvas   *canvas;
   JSValue               *args;
   int                    n;

   n = CGContext_arguments( ctx, this_val, argc, argv, &canvas, &args);
   if( canvas)
      [canvas setMiterLimit:mulle_js_number_argument( ctx, n, args, 0)];
   return( JS_UNDEFINED);
}


static JSValue   CGContext_function_setStrokeWidth( JSContext *ctx, JSValue *this_val, int argc, JSValue *argv)
{
   MulleGraphicsCanvas   *canvas;
   JSValue               *args;
   int                    n;

   n = CGContext_arguments( ctx, this_val, argc, argv, &canvas, &args);
   if( canvas)
      [canvas setLineWidth:mulle_js_number_argument( ctx, n, args, 0)];
   return( JS_UNDEFINED);
}


static JSValue   CGContext_function_setGlobalCompositeOperation( JSContext *ctx, JSValue *this_val, int argc, JSValue *argv)
{
   MulleGraphicsCanvas   *canvas;
   JSValue               *args;
   int                    n;

   n = CGContext_arguments( ctx, this_val, argc, argv, &canvas, &args);
   if( canvas)
      [canvas setGlobalCompositeOperationValue:mulle_js_int_argument( ctx, n, args, 0)];
   return( JS_UNDEFINED);
}


static JSValue   CGContext_function_setShapeAntiAlias( JSContext *ctx, JSValue *this_val, int argc, JSValue *argv)
{
   MulleGraphicsCanvas   *canvas;
   JSValue               *args;
   int                    n;

   n = CGContext_arguments( ctx, this_val, argc, argv, &canvas, &args);
   if( canvas)
      [canvas setShapeAntiAlias:mulle_js_boolean_argument( ctx, n, args, 0)];
   return( JS_UNDEFINED);
}


static JSValue   CGContext_function_setBezierTessellation( JSContext *ctx, JSValue *this_val, int argc, JSValue *argv)
{
   MulleGraphicsCanvas   *canvas;
   JSValue               *args;
   int                    n;

   n = CGContext_arguments( ctx, this_val, argc, argv, &canvas, &args);
   if( canvas)
      [canvas setBezierTessellation:mulle_js_int_argument( ctx, n, args, 0)];
   return( JS_UNDEFINED);
}


static JSValue   CGContext_function_setGlobalAlpha( JSContext *ctx, JSValue *this_val, int argc, JSValue *argv)
{
   MulleGraphicsCanvas   *canvas;
   JSValue               *args;
   int                    n;

   n = CGContext_arguments( ctx, this_val, argc, argv, &canvas, &args);
   if( canvas)
      [canvas setGlobalAlpha:mulle_js_number_argument( ctx, n, args, 0)];
   return( JS_UNDEFINED);
}


static JSValue   CGContext_function_setGlobalCompositeBlendFunc( JSContext *ctx, JSValue *this_val, int argc, JSValue *argv)
{
   MulleGraphicsCanvas   *canvas;
   JSValue               *args;
   int                    n;

   n = CGContext_arguments( ctx, this_val, argc, argv, &canvas, &args);
   if( canvas)
      [canvas setGlobalCompositeBlendFunc:mulle_js_int_argument( ctx, n, args, 0)
                                  dfactor:mulle_js_int_argument( ctx, n, args, 1)];
   return( JS_UNDEFINED);
}


static JSValue   CGContext_function_setGlobalCompositeBlendFuncSeparate( JSContext *ctx, JSValue *this_val, int argc, JSValue *argv)
{
   MulleGraphicsCanvas   *canvas;
   JSValue               *args;
   int                    n;

   n = CGContext_arguments( ctx, this_val, argc, argv, &canvas, &args);
   if( canvas)
      [canvas setGlobalCompositeBlendFuncSeparate:mulle_js_int_argument( ctx, n, args, 0)
                                          dstRGB:mulle_js_int_argument( ctx, n, args, 1)
                                        srcAlpha:mulle_js_int_argument( ctx, n, args, 2)
                                        dstAlpha:mulle_js_int_argument( ctx, n, args, 3)];
   return( JS_UNDEFINED);
}


static JSValue  global_function_degToRad( JSContext *ctx, JSValue *this_val, int argc, JSValue *argv)
{
   double   value;

   value = mulle_js_number_argument( ctx, argc, argv, 0);
   return( JS_NewFloat64( ctx, CADegreesToAngle( value)));
}


static JSValue  global_function_radToDeg( JSContext *ctx, JSValue *this_val, int argc, JSValue *argv)
{
   double   value;

   value = mulle_js_number_argument( ctx, argc, argv, 0);
   return( JS_NewFloat64( ctx, CAAngleToDegrees( value)));
}


static JSValue  CGColor_function_createRGBf( JSContext *ctx, JSValue *this_val, int argc, JSValue *argv)
{
   CGColor   color;

   color = CGColorMakeWithRGB( mulle_js_number_argument( ctx, argc, argv, 0),
                               mulle_js_number_argument( ctx, argc, argv, 1),
                               mulle_js_number_argument( ctx, argc, argv, 2));
   return( mulle_js_push_CGColor( ctx, color));
}


static JSValue  CGColor_function_createRGBAf( JSContext *ctx, JSValue *this_val, int argc, JSValue *argv)
{
   CGColor   color;

   color = CGColorMakeWithRGBA( mulle_js_number_argument( ctx, argc, argv, 0),
                                mulle_js_number_argument( ctx, argc, argv, 1),
                                mulle_js_number_argument( ctx, argc, argv, 2),
                                mulle_js_number_argument( ctx, argc, argv, 3));
   return( mulle_js_push_CGColor( ctx, color));
}


static JSValue  CGColor_function_createHSL( JSContext *ctx, JSValue *this_val, int argc, JSValue *argv)
{
   CGColor   color;

   color = CGColorMakeWithHSL( mulle_js_number_argument( ctx, argc, argv, 0),
                               mulle_js_number_argument( ctx, argc, argv, 1),
                               mulle_js_number_argument( ctx, argc, argv, 2));
   return( mulle_js_push_CGColor( ctx, color));
}


static JSValue  CGColor_function_createLerpRGBA( JSContext *ctx, JSValue *this_val, int argc, JSValue *argv)
{
   CGColor   color1;
   CGColor   color2;

   if( ! mulle_js_cgcolor_of( ctx, argc > 0 ? argv[ 0] : JS_UNDEFINED, &color1) ||
       ! mulle_js_cgcolor_of( ctx, argc > 1 ? argv[ 1] : JS_UNDEFINED, &color2))
      return( JS_UNDEFINED);

   return( mulle_js_push_CGColor( ctx, CGColorInterpolate( color1, color2,
                                                          mulle_js_number_argument( ctx, argc, argv, 2))));
}


static JSValue  CGColor_function_createFromCString( JSContext *ctx, JSValue *this_val, int argc, JSValue *argv)
{
   char      *s;
   CGColor    color;

   s = mulle_js_copy_argument( ctx, argc, argv, 0);
   if( ! s)
      return( JS_UNDEFINED);

   color = CGColorMakeWithUTF8String( s);
   mulle_free( s);

   return( mulle_js_push_CGColor( ctx, color));
}


static JSValue   CGPaint_prototype_addColorStop( JSContext *ctx, JSValue *this_val, int argc, JSValue *argv)
{
   struct mulle_js_paint   paint;
   JSValue                  object;
   char                    *style;
   CGColor                  color;
   double                   offset;

   object = *this_val;
   if( mulle_js_tag_of_object( ctx, object) != MULLE_JS_CANVAS_TAG_PAINT)
      return( JS_UNDEFINED);

   mulle_js_paint_load( ctx, object, &paint);

   offset = mulle_js_number_argument( ctx, argc, argv, 0);
   style  = mulle_js_copy_argument( ctx, argc, argv, 1);
   if( style)
   {
      color = CGColorMakeWithUTF8String( style);
      mulle_free( style);

      CGPaint_append_stop( ctx, object, offset, color);

      if( offset == 0.0)
      {
         paint.innerColor = color;
         mulle_js_paint_store( ctx, object, &paint);
      }
      else
      {
         if( offset == 1.0)
         {
            paint.outerColor = color;
            mulle_js_paint_store( ctx, object, &paint);
         }
      }
   }
   return( JS_UNDEFINED);
}


static JSValue   CGContext_getter_FillStyle( JSContext *ctx, JSValue *this_val, int argc, JSValue *argv)
{
   return( CGContext_state_get_value( ctx, *this_val, "fillStyle", "#000000"));
}


static JSValue   CGContext_getter_Font( JSContext *ctx, JSValue *this_val, int argc, JSValue *argv)
{
   return( CGContext_state_get_string( ctx, *this_val, "font", "10px sans"));
}


static JSValue   CGContext_getter_GlobalAlpha( JSContext *ctx, JSValue *this_val, int argc, JSValue *argv)
{
   return( JS_NewFloat64( ctx, CGContext_state_get_number( ctx, *this_val,
                                                           "globalAlpha", 1.0)));
}


static JSValue   CGContext_getter_GlobalCompositeOperation( JSContext *ctx, JSValue *this_val, int argc, JSValue *argv)
{
   return( CGContext_state_get_string( ctx, *this_val,
                                       "globalCompositeOperation",
                                       "source-over"));
}


static JSValue   CGContext_getter_LineCap( JSContext *ctx, JSValue *this_val, int argc, JSValue *argv)
{
   return( CGContext_state_get_string( ctx, *this_val, "lineCap", "butt"));
}


static JSValue   CGContext_getter_LineJoin( JSContext *ctx, JSValue *this_val, int argc, JSValue *argv)
{
   return( CGContext_state_get_string( ctx, *this_val, "lineJoin", "miter"));
}


static JSValue   CGContext_getter_LineWidth( JSContext *ctx, JSValue *this_val, int argc, JSValue *argv)
{
   return( JS_NewFloat64( ctx, CGContext_state_get_number( ctx, *this_val,
                                                           "lineWidth", 1.0)));
}


static JSValue   CGContext_getter_MiterLimit( JSContext *ctx, JSValue *this_val, int argc, JSValue *argv)
{
   return( JS_NewFloat64( ctx, CGContext_state_get_number( ctx, *this_val,
                                                           "miterLimit", 10.0)));
}


static JSValue   CGContext_getter_StrokeStyle( JSContext *ctx, JSValue *this_val, int argc, JSValue *argv)
{
   return( CGContext_state_get_value( ctx, *this_val, "strokeStyle", "#000000"));
}


static JSValue   CGContext_getter_TextAlign( JSContext *ctx, JSValue *this_val, int argc, JSValue *argv)
{
   return( CGContext_state_get_string( ctx, *this_val, "textAlign", "start"));
}


static JSValue   CGContext_getter_TextBaseline( JSContext *ctx, JSValue *this_val, int argc, JSValue *argv)
{
   return( CGContext_state_get_string( ctx, *this_val,
                                       "textBaseline", "alphabetic"));
}


static JSValue   CGContext_getter_LetterSpacing( JSContext *ctx, JSValue *this_val, int argc, JSValue *argv)
{
   return( JS_NewFloat64( ctx, CGContext_state_get_number( ctx, *this_val,
                                                           "letterSpacing", 0.0)));
}


static JSValue   CGContext_setter_LetterSpacing( JSContext *ctx, JSValue *this_val, int argc, JSValue *argv)
{
   MulleGraphicsCanvas   *canvas;
   CGFloat                value;

   canvas = CGContext_of_property( ctx, this_val);
   if( canvas)
   {
      value = mulle_js_number_argument( ctx, argc, argv, 0);
      if( isfinite( value))
      {
         [canvas setTextLetterSpacing:value];
         CGContext_state_set_number( ctx, *this_val, "letterSpacing", value);
      }
   }
   return( JS_UNDEFINED);
}


static struct
{
   char        *name;
   JSCFunction *getter;
   JSCFunction *setter;
} CGContext_property_table[] =
{
   { "fillStyle",    CGContext_getter_FillStyle,    CGContext_setter_FillStyle    },
   { "font",         CGContext_getter_Font,         CGContext_setter_Font         },
   { "globalAlpha",  CGContext_getter_GlobalAlpha,  CGContext_setter_GlobalAlpha  },
   { "globalCompositeOperation", CGContext_getter_GlobalCompositeOperation,
                                  CGContext_setter_GlobalCompositeOperation },
   { "lineCap",      CGContext_getter_LineCap,      CGContext_setter_LineCap      },
   { "lineJoin",     CGContext_getter_LineJoin,     CGContext_setter_LineJoin     },
   { "lineWidth",    CGContext_getter_LineWidth,    CGContext_setter_LineWidth    },
   { "miterLimit",   CGContext_getter_MiterLimit,   CGContext_setter_MiterLimit   },
   { "strokeStyle",  CGContext_getter_StrokeStyle,  CGContext_setter_StrokeStyle  },
   { "textAlign",    CGContext_getter_TextAlign,    CGContext_setter_TextAlign    },
   { "textBaseline", CGContext_getter_TextBaseline, CGContext_setter_TextBaseline },
   { "letterSpacing", CGContext_getter_LetterSpacing, CGContext_setter_LetterSpacing },
   { NULL, NULL, NULL }
};


static JSValue   CGContext_state_get( JSContext *ctx, JSValue object, char *key)
{
   JSGCRef   state_ref;
   JSValue   value;

   if( ! mulle_js_canvas_of( ctx, object))
      return( JS_UNDEFINED);

   JS_AddGCRef( ctx, &state_ref);
   state_ref.val = JS_GetPropertyStr( ctx, object, MULLE_JS_CANVAS_STATE_KEY);
   if( JS_IsException( state_ref.val) ||
       JS_IsUndefined( state_ref.val) ||
       JS_IsNull( state_ref.val))
      value = JS_UNDEFINED;
   else
      value = JS_GetPropertyStr( ctx, state_ref.val, key);
   JS_DeleteGCRef( ctx, &state_ref);
   return( value);
}


static double   CGContext_state_get_number( JSContext *ctx,
                                            JSValue object,
                                            char *key,
                                            double fallback)
{
   JSGCRef   value_ref;
   double    value;

   JS_AddGCRef( ctx, &value_ref);
   value_ref.val = CGContext_state_get( ctx, object, key);
   if( JS_IsException( value_ref.val) ||
       JS_IsUndefined( value_ref.val) ||
       JS_IsNull( value_ref.val))
      value = fallback;
   else
   {
      value = fallback;
      if( JS_ToNumber( ctx, &value, value_ref.val))
         value = fallback;
   }
   JS_DeleteGCRef( ctx, &value_ref);
   return( value);
}


static JSValue   CGContext_state_get_string( JSContext *ctx,
                                             JSValue object,
                                             char *key,
                                             char *fallback)
{
   JSGCRef   value_ref;
   JSValue   value;

   JS_AddGCRef( ctx, &value_ref);
   value_ref.val = CGContext_state_get( ctx, object, key);
   if( JS_IsException( value_ref.val) ||
       JS_IsUndefined( value_ref.val) ||
       JS_IsNull( value_ref.val))
      value = JS_NewString( ctx, fallback);
   else
      if( JS_IsString( ctx, value_ref.val))
         value = value_ref.val;
      else
         value = JS_ToString( ctx, value_ref.val);
   JS_DeleteGCRef( ctx, &value_ref);
   return( value);
}


static JSValue   CGContext_state_get_value( JSContext *ctx,
                                            JSValue object,
                                            char *key,
                                            char *fallback)
{
   JSGCRef   value_ref;
   JSValue   value;

   JS_AddGCRef( ctx, &value_ref);
   value_ref.val = CGContext_state_get( ctx, object, key);
   if( JS_IsException( value_ref.val) ||
       JS_IsUndefined( value_ref.val) ||
       JS_IsNull( value_ref.val))
      value = JS_NewString( ctx, fallback);
   else
      value = value_ref.val;
   JS_DeleteGCRef( ctx, &value_ref);
   return( value);
}


static void   CGContext_state_set( JSContext *ctx,
                                   JSValue object,
                                   char *key,
                                   JSValue value)
{
   JSGCRef   object_ref;
   JSGCRef   state_ref;
   JSGCRef   value_ref;

   if( ! mulle_js_canvas_of( ctx, object))
      return;

   JS_AddGCRef( ctx, &object_ref);
   JS_AddGCRef( ctx, &state_ref);
   JS_AddGCRef( ctx, &value_ref);

   object_ref.val = object;
   state_ref.val  = JS_GetPropertyStr( ctx, object_ref.val,
                                       MULLE_JS_CANVAS_STATE_KEY);
   if( ! JS_IsException( state_ref.val) &&
       ! JS_IsUndefined( state_ref.val) &&
       ! JS_IsNull( state_ref.val))
   {
      value_ref.val = value;
      JS_SetPropertyStr( ctx, state_ref.val, key, value_ref.val);
   }

   JS_DeleteGCRef( ctx, &value_ref);
   JS_DeleteGCRef( ctx, &state_ref);
   JS_DeleteGCRef( ctx, &object_ref);
}


static void   CGContext_state_set_number( JSContext *ctx,
                                          JSValue object,
                                          char *key,
                                          double value)
{
   JSGCRef   value_ref;

   JS_AddGCRef( ctx, &value_ref);
   value_ref.val = JS_NewFloat64( ctx, value);
   if( ! JS_IsException( value_ref.val))
      CGContext_state_set( ctx, object, key, value_ref.val);
   JS_DeleteGCRef( ctx, &value_ref);
}


static void   CGContext_state_set_string( JSContext *ctx,
                                          JSValue object,
                                          char *key,
                                          char *value)
{
   JSGCRef   value_ref;

   JS_AddGCRef( ctx, &value_ref);
   value_ref.val = JS_NewString( ctx, value);
   if( ! JS_IsException( value_ref.val))
      CGContext_state_set( ctx, object, key, value_ref.val);
   JS_DeleteGCRef( ctx, &value_ref);
}


static void   CGContext_state_defaults( JSContext *ctx, JSValue object)
{
   CGContext_state_set_string( ctx, object, "fillStyle", "#000000");
   CGContext_state_set_string( ctx, object, "font", "10px sans");
   CGContext_state_set_number( ctx, object, "globalAlpha", 1.0);
   CGContext_state_set_string( ctx, object, "globalCompositeOperation",
                               "source-over");
   CGContext_state_set_string( ctx, object, "lineCap", "butt");
   CGContext_state_set_string( ctx, object, "lineJoin", "miter");
   CGContext_state_set_number( ctx, object, "lineWidth", 1.0);
   CGContext_state_set_number( ctx, object, "miterLimit", 10.0);
   CGContext_state_set_string( ctx, object, "strokeStyle", "#000000");
   CGContext_state_set_string( ctx, object, "textAlign", "start");
   CGContext_state_set_string( ctx, object, "textBaseline", "alphabetic");
   CGContext_state_set_number( ctx, object, "letterSpacing", 0.0);
}


static void   CGContext_state_apply( JSContext *ctx, JSValue object)
{
   MulleGraphicsCanvas   *canvas;
   JSGCRef                object_ref;
   JSGCRef                value_ref;
   int                    i;

   if( ! mulle_js_canvas_of( ctx, object))
      return;

   JS_AddGCRef( ctx, &object_ref);
   JS_AddGCRef( ctx, &value_ref);

   object_ref.val = object;
   canvas         = mulle_js_canvas_of( ctx, object_ref.val);
   if( canvas)
   {
      for( i = 0; CGContext_property_table[ i].name; i++)
      {
         value_ref.val = CGContext_state_get( ctx, object_ref.val,
                                               CGContext_property_table[ i].name);
         if( JS_IsException( value_ref.val) ||
             JS_IsUndefined( value_ref.val) ||
             JS_IsNull( value_ref.val))
            continue;
         CGContext_property_table[ i].setter( ctx, &object_ref.val, 1,
                                              &value_ref.val);
      }
   }

   JS_DeleteGCRef( ctx, &value_ref);
   JS_DeleteGCRef( ctx, &object_ref);
}


static JSValue   CGContext_state_snapshot( JSContext *ctx, JSValue object)
{
   JSGCRef   object_ref;
   JSGCRef   snapshot_ref;
   JSGCRef   value_ref;
   JSValue   snapshot;
   int       i;

   JS_AddGCRef( ctx, &object_ref);
   JS_AddGCRef( ctx, &snapshot_ref);
   JS_AddGCRef( ctx, &value_ref);

   object_ref.val   = object;
   snapshot_ref.val = JS_NewObject( ctx);
   if( ! JS_IsException( snapshot_ref.val))
   {
      for( i = 0; CGContext_property_table[ i].name; i++)
      {
         value_ref.val = CGContext_state_get( ctx, object_ref.val,
                                               CGContext_property_table[ i].name);
         if( JS_IsException( value_ref.val) ||
             JS_IsUndefined( value_ref.val) ||
             JS_IsNull( value_ref.val))
            continue;
         JS_SetPropertyStr( ctx, snapshot_ref.val,
                            CGContext_property_table[ i].name,
                            value_ref.val);
      }
   }

   snapshot = snapshot_ref.val;
   JS_DeleteGCRef( ctx, &value_ref);
   JS_DeleteGCRef( ctx, &snapshot_ref);
   JS_DeleteGCRef( ctx, &object_ref);
   return( snapshot);
}


static void   CGContext_state_save( JSContext *ctx, JSValue object)
{
   JSGCRef   object_ref;
   JSGCRef   snapshot_ref;
   JSGCRef   stack_ref;
   double    length;

   JS_AddGCRef( ctx, &object_ref);
   JS_AddGCRef( ctx, &snapshot_ref);
   JS_AddGCRef( ctx, &stack_ref);

   object_ref.val = object;
   stack_ref.val  = JS_GetPropertyStr( ctx, object_ref.val,
                                       MULLE_JS_CANVAS_STACK_KEY);
   if( JS_IsException( stack_ref.val) ||
       JS_IsUndefined( stack_ref.val) ||
       JS_IsNull( stack_ref.val))
   {
      stack_ref.val = JS_NewArray( ctx, 0);
      if( ! JS_IsException( stack_ref.val))
         JS_SetPropertyStr( ctx, object_ref.val,
                            MULLE_JS_CANVAS_STACK_KEY, stack_ref.val);
   }

   if( ! JS_IsException( stack_ref.val) &&
       ! JS_IsUndefined( stack_ref.val) &&
       ! JS_IsNull( stack_ref.val))
   {
      length = mulle_js_number_property( ctx, stack_ref.val, "length");
      snapshot_ref.val = CGContext_state_snapshot( ctx, object_ref.val);
      if( ! JS_IsException( snapshot_ref.val))
         JS_SetPropertyUint32( ctx, stack_ref.val, (uint32_t) length,
                               snapshot_ref.val);
   }

   JS_DeleteGCRef( ctx, &stack_ref);
   JS_DeleteGCRef( ctx, &snapshot_ref);
   JS_DeleteGCRef( ctx, &object_ref);
}


static void   CGContext_state_restore( JSContext *ctx, JSValue object)
{
   MulleGraphicsCanvas   *canvas;
   JSGCRef                object_ref;
   JSGCRef                snapshot_ref;
   JSGCRef                stack_ref;
   JSGCRef                value_ref;
   double                 length;
   int                    i;

   if( ! mulle_js_canvas_of( ctx, object))
      return;

   JS_AddGCRef( ctx, &object_ref);
   JS_AddGCRef( ctx, &snapshot_ref);
   JS_AddGCRef( ctx, &stack_ref);
   JS_AddGCRef( ctx, &value_ref);

   object_ref.val = object;
   canvas         = mulle_js_canvas_of( ctx, object_ref.val);
   if( ! canvas)
      goto done;

   stack_ref.val = JS_GetPropertyStr( ctx, object_ref.val,
                                       MULLE_JS_CANVAS_STACK_KEY);
   if( JS_IsException( stack_ref.val) ||
       JS_IsUndefined( stack_ref.val) ||
       JS_IsNull( stack_ref.val))
      goto done;

   length = mulle_js_number_property( ctx, stack_ref.val, "length");
   if( length < 1.0)
      goto done;

   snapshot_ref.val = JS_GetPropertyUint32( ctx, stack_ref.val,
                                            (uint32_t) (length - 1.0));
   if( JS_IsException( snapshot_ref.val) ||
       JS_IsUndefined( snapshot_ref.val) ||
       JS_IsNull( snapshot_ref.val))
      goto done;

   JS_SetPropertyStr( ctx, stack_ref.val, "length",
                      JS_NewInt32( ctx, (int32_t) (length - 1.0)));

   for( i = 0; CGContext_property_table[ i].name; i++)
   {
      value_ref.val = JS_GetPropertyStr( ctx, snapshot_ref.val,
                                         CGContext_property_table[ i].name);
      if( JS_IsException( value_ref.val) ||
          JS_IsUndefined( value_ref.val) ||
          JS_IsNull( value_ref.val))
         continue;
      CGContext_property_table[ i].setter( ctx, &object_ref.val, 1,
                                           &value_ref.val);
   }

done:
   JS_DeleteGCRef( ctx, &value_ref);
   JS_DeleteGCRef( ctx, &stack_ref);
   JS_DeleteGCRef( ctx, &snapshot_ref);
   JS_DeleteGCRef( ctx, &object_ref);
}


static void   CGContext_state_init( JSContext *ctx, JSValue object)
{
   JSGCRef   object_ref;
   JSGCRef   stack_ref;
   JSGCRef   state_ref;

   JS_AddGCRef( ctx, &object_ref);
   JS_AddGCRef( ctx, &stack_ref);
   JS_AddGCRef( ctx, &state_ref);

   object_ref.val = object;
   state_ref.val  = JS_NewObject( ctx);
   stack_ref.val  = JS_NewArray( ctx, 0);
   if( ! JS_IsException( state_ref.val) &&
       ! JS_IsException( stack_ref.val))
   {
      JS_SetPropertyStr( ctx, object_ref.val,
                         MULLE_JS_CANVAS_STATE_KEY, state_ref.val);
      JS_SetPropertyStr( ctx, object_ref.val,
                         MULLE_JS_CANVAS_STACK_KEY, stack_ref.val);
      CGContext_state_defaults( ctx, object_ref.val);
   }

   JS_DeleteGCRef( ctx, &state_ref);
   JS_DeleteGCRef( ctx, &stack_ref);
   JS_DeleteGCRef( ctx, &object_ref);
}


static void   CGContext_state_reset( JSContext *ctx, JSValue object)
{
   JSGCRef   object_ref;
   JSGCRef   stack_ref;

   if( ! mulle_js_canvas_of( ctx, object))
      return;

   JS_AddGCRef( ctx, &object_ref);
   JS_AddGCRef( ctx, &stack_ref);

   object_ref.val = object;
   stack_ref.val  = JS_GetPropertyStr( ctx, object_ref.val,
                                       MULLE_JS_CANVAS_STACK_KEY);
   if( ! JS_IsException( stack_ref.val) &&
       ! JS_IsUndefined( stack_ref.val) &&
       ! JS_IsNull( stack_ref.val))
      JS_SetPropertyStr( ctx, stack_ref.val, "length", JS_NewInt32( ctx, 0));

   CGContext_state_defaults( ctx, object_ref.val);
   CGContext_state_apply( ctx, object_ref.val);

   JS_DeleteGCRef( ctx, &stack_ref);
   JS_DeleteGCRef( ctx, &object_ref);
}


static JSValue   CGContext_function_clip( JSContext *ctx, JSValue *this_val, int argc, JSValue *argv)
{
   MulleGraphicsCanvas        *canvas;
   MulleGraphicsCanvasPath    *path;
   JSValue                    *args;
   char                       *rule;
   int                         n;
   int                         rule_index;

   n = CGContext_arguments( ctx, this_val, argc, argv, &canvas, &args);
   if( ! canvas)
      return( JS_UNDEFINED);

   path       = n > 0 ? CGPath2D_of_value( ctx, args[ 0]) : NULL;
   rule_index = path ? 1 : 0;
   if( n > rule_index)
   {
      rule = mulle_js_copy_argument( ctx, n, args, rule_index);
      if( rule)
      {
         if( ! strcmp( rule, "nonzero"))
            ;
         else
         {
            if( ! strcmp( rule, "evenodd"))
               mulle_js_type_error( ctx, "evenodd clip rule is not supported");
            else
               mulle_js_type_error( ctx, "invalid clip rule \"%s\"", rule);
            mulle_free( rule);
            return( JS_EXCEPTION);
         }
         mulle_free( rule);
      }
   }

   if( path)
      [canvas clipPath:path];
   else
      [canvas clip];
   return( JS_UNDEFINED);
}


static JSValue   CGContext_function_resetClip( JSContext *ctx, JSValue *this_val, int argc, JSValue *argv)
{
   MulleGraphicsCanvas   *canvas;
   JSValue               *args;

   CGContext_arguments( ctx, this_val, argc, argv, &canvas, &args);
   if( canvas)
      [canvas resetClip];
   return( JS_UNDEFINED);
}


static struct mulle_js_function_table  CGContext_function_table[] =
{
   mulle_js_define( CGContext_function_arc, 6),
   mulle_js_define( CGContext_function_arcTo, 5),
   mulle_js_define( CGContext_function_beginPath, 0 ),
   mulle_js_define( CGContext_function_bezierCurveTo, 6),
   mulle_js_define( CGContext_function_clearRect, 4),
   mulle_js_define( CGContext_function_clip, 2),
   mulle_js_define( CGContext_function_closePath, 0),
   mulle_js_define( CGContext_function_createImageData, 2),
   mulle_js_define( CGContext_function_createLinearGradient, 4),
   mulle_js_define( CGContext_function_createLayer, 2),
   mulle_js_define( CGContext_function_createPattern, 2),
   mulle_js_define( CGContext_function_createRadialGradient, 6),
   mulle_js_define( CGContext_function_applyShader, 4),
   mulle_js_define( CGContext_function_composite, 5),
   mulle_js_define( CGContext_function_setTarget, 1),
   mulle_js_define( CGContext_function_drawImage, 9),
   mulle_js_define( CGContext_function_ellipse, 8),
   mulle_js_define( CGContext_function_getContextAttributes, 0),
   mulle_js_define( CGContext_function_getImageData, 4),
   mulle_js_define( CGContext_function_getTransform, 0),
   mulle_js_define( CGContext_function_isContextLost, 0),
   mulle_js_define( CGContext_function_isPointInPath, 4),
   mulle_js_define( CGContext_function_isPointInStroke, 3),
   mulle_js_define( CGContext_function_putImageData, 3),
   mulle_js_define( CGContext_function_fill, 2),
   mulle_js_define( CGContext_function_fillRect, 4),
   mulle_js_define( CGContext_function_fillText, 4),
   mulle_js_define( CGContext_function_lineTo, 2),
   mulle_js_define( CGContext_function_measureText, 1),
   mulle_js_define( CGContext_function_moveTo, 2),
   mulle_js_define( CGContext_function_quadraticCurveTo, 4),
   mulle_js_define( CGContext_function_rect, 4),
   mulle_js_define( CGContext_function_reset, 0),
   mulle_js_define( CGContext_function_resetClip, 0),
   mulle_js_define( CGContext_function_resetTransform, 0),
   mulle_js_define( CGContext_function_restore, 0),
   mulle_js_define( CGContext_function_rotate, 1),
   mulle_js_define( CGContext_function_roundRect, 5),
   mulle_js_define( CGContext_function_save, 0),
   mulle_js_define( CGContext_function_scale, 2),
   mulle_js_define( CGContext_function_setTransform, 6),
   mulle_js_define( CGContext_function_stroke, 0),
   mulle_js_define( CGContext_function_strokeRect, 4),
   mulle_js_define( CGContext_function_translate, 2),
   mulle_js_define( CGContext_function_transform, 6),
   { NULL, 0 }
};


static struct mulle_js_function_table  CGPaint_function_table[] =
{
   mulle_js_define( CGPaint_prototype_addColorStop, 2),
   { NULL, 0 }
};


static struct mulle_js_function_table  Path2D_function_table[] =
{
   mulle_js_define( Path2D_function_moveTo, 2),
   mulle_js_define( Path2D_function_lineTo, 2),
   mulle_js_define( Path2D_function_quadraticCurveTo, 4),
   mulle_js_define( Path2D_function_bezierCurveTo, 6),
   mulle_js_define( Path2D_function_arcTo, 5),
   mulle_js_define( Path2D_function_rect, 4),
   mulle_js_define( Path2D_function_arc, 6),
   mulle_js_define( Path2D_function_ellipse, 8),
   mulle_js_define( Path2D_function_roundRect, 5),
   mulle_js_define( Path2D_function_closePath, 0),
   mulle_js_define( Path2D_function_addPath, 2),
   { NULL, 0 }
};


static struct
{
   char        *name;
   JSCFunction *f;
   int          n_args;
} cg_global_function_table[] =
{
   { "cgArc",                     CGContext_function_arc, 7 },
   { "cgArcTo",                   CGContext_function_arcTo, 6 },
   { "cgBeginPath",               CGContext_function_beginPath, 1 },
   { "cgBezierTo",                CGContext_function_bezierCurveTo, 7 },
   { "cgBoxGradient",             CGContext_global_function_boxGradient, 9 },
   { "cgCircle",                  CGContext_function_circle, 5 },
   { "cgClosePath",               CGContext_function_closePath, 1 },
   { "cgEllipse",                 CGContext_function_ellipse, 5 },
   { "cgFill",                    CGContext_function_fill, 1 },
   { "cgGetImageData",            CGContext_function_getImageData, 5 },
   { "cgPutImageData",            CGContext_function_putImageData, 4 },
   { "cgImagePattern",            CGContext_function_imagePattern, 8 },
   { "cgIntersectScissor",        CGContext_function_intersectScissor, 5 },
   { "cgLinearGradient",          CGContext_global_function_linearGradient, 7 },
   { "cgLineTo",                  CGContext_function_lineTo, 3 },
   { "cgMoveTo",                  CGContext_function_moveTo, 3 },
   { "cgQuadTo",                  CGContext_function_quadraticCurveTo, 5 },
   { "cgRadialGradient",          CGContext_global_function_radialGradient, 7 },
   { "cgRect",                    CGContext_function_rect, 5 },
   { "cgResetScissor",            CGContext_function_resetScissor, 1 },
   { "cgResetTransform",          CGContext_function_resetTransform, 1 },
   { "cgRestore",                 CGContext_function_restore, 1 },
   { "cgRotate",                  CGContext_function_rotate, 2 },
   { "cgRoundedRect",             CGContext_function_roundRect, 6 },
   { "cgRoundedRectVarying",      CGContext_function_roundRectVarying, 9 },
   { "cgSave",                    CGContext_function_save, 1 },
   { "cgScale",                   CGContext_function_scale, 3 },
   { "cgScissor",                 CGContext_function_scissor, 5 },
   { "cgSetupForEffectRender",    CGContext_function_setupForEffectRender, 1 },
   { "cgBezierTessellation",      CGContext_function_setBezierTessellation, 2 },
   { "cgFillColor",               CGContext_function_setFillColor, 2 },
   { "cgFillPaint",               CGContext_function_setFillPaint, 2 },
   { "cgFontBlur",                CGContext_function_setFontBlur, 2 },
   { "cgFontFace",                CGContext_function_setFontFace, 2 },
   { "cgFontFaceId",              CGContext_function_setFontFaceId, 2 },
   { "cgFontSize",                CGContext_function_setFontSize, 2 },
   { "cgGlobalAlpha",             CGContext_function_setGlobalAlpha, 2 },
   { "cgGlobalCompositeBlendFunc", CGContext_function_setGlobalCompositeBlendFunc, 3 },
   { "cgGlobalCompositeBlendFuncSeparate", CGContext_function_setGlobalCompositeBlendFuncSeparate, 5 },
   { "cgGlobalCompositeOperation", CGContext_function_setGlobalCompositeOperation, 2 },
   { "cgLineCap",                 CGContext_function_setLineCap, 2 },
   { "cgMiterLimit",              CGContext_function_setMiterLimit, 2 },
   { "cgPathWinding",             CGContext_function_setPathWinding, 2 },
   { "cgShapeAntiAlias",          CGContext_function_setShapeAntiAlias, 2 },
   { "cgStrokeColor",             CGContext_function_setStrokeColor, 2 },
   { "cgStrokePaint",             CGContext_function_setStrokePaint, 2 },
   { "cgStrokeWidth",             CGContext_function_setStrokeWidth, 2 },
   { "setTextAlign",              CGContext_function_setTextAlign, 2 },
   { "cgTextColor",               CGContext_function_setTextColor, 3 },
   { "cgTextLetterSpacing",       CGContext_function_setTextLetterSpacing, 2 },
   { "cgTextLineHeight",          CGContext_function_setTextLineHeight, 2 },
   { "cgSkewX",                   CGContext_function_skewX, 2 },
   { "cgSkewY",                   CGContext_function_skewY, 2 },
   { "cgStroke",                  CGContext_function_stroke, 1 },
   { "cgText",                    CGContext_function_text, 5 },
   { "cgTextBox",                 CGContext_function_textBox, 6 },
   { "cgTransform",               CGContext_function_transform, 7 },
   { "cgTranslate",               CGContext_function_translate, 3 },
   { NULL, NULL, 0 }
};


JSValue   mulle_js_push_CGContext( JSContext *ctx, void *pointer, float w, float h)
{
   JSGCRef                object_ref;
   JSValue                object;
   JSValue                canvas;
   MulleGraphicsCanvas   *native;

   native = [MulleGraphicsCanvas canvasWithContext:(CGContext *) pointer
                                             width:w
                                            height:h];

   JS_AddGCRef( ctx, &object_ref);

   object_ref.val = mulle_js_new_tagged_object( ctx, MULLE_JS_CANVAS_TAG_CONTEXT);
   if( ! JS_IsException( object_ref.val))
   {
      JS_SetOpaque( ctx, object_ref.val, native);

      CGContext_state_init( ctx, object_ref.val);
      CGContext_state_apply( ctx, object_ref.val);

      mulle_js_set_number_property( ctx, object_ref.val, "width", w);
      mulle_js_set_number_property( ctx, object_ref.val, "height", h);

      canvas = JS_NewObject( ctx);
      if( ! JS_IsException( canvas))
      {
         mulle_js_set_number_property( ctx, canvas, "width", w);
         mulle_js_set_number_property( ctx, canvas, "height", h);
         JS_SetPropertyStr( ctx, object_ref.val, "canvas", canvas);
      }
   }

   object = object_ref.val;
   JS_DeleteGCRef( ctx, &object_ref);
   return( object);
}


JSValue  mulle_js_push_CGColor( JSContext *ctx, CGColor color)
{
   JSGCRef   object_ref;
   JSValue   object;

   JS_AddGCRef( ctx, &object_ref);

   object_ref.val = mulle_js_new_tagged_object( ctx, MULLE_JS_CANVAS_TAG_COLOR);
   if( ! JS_IsException( object_ref.val))
   {
      mulle_js_set_number_property( ctx, object_ref.val, "r", color.r);
      mulle_js_set_number_property( ctx, object_ref.val, "g", color.g);
      mulle_js_set_number_property( ctx, object_ref.val, "b", color.b);
      mulle_js_set_number_property( ctx, object_ref.val, "a", color.a);
   }

   object = object_ref.val;
   JS_DeleteGCRef( ctx, &object_ref);
   return( object);
}


int   mulle_js_cgcolor_of( JSContext *ctx, JSValue value, CGColor *p_color)
{
   if( mulle_js_tag_of_object( ctx, value) != MULLE_JS_CANVAS_TAG_COLOR)
      return( 0);

   p_color->r = mulle_js_number_property( ctx, value, "r");
   p_color->g = mulle_js_number_property( ctx, value, "g");
   p_color->b = mulle_js_number_property( ctx, value, "b");
   p_color->a = mulle_js_number_property( ctx, value, "a");
   return( 1);
}


JSValue   mulle_js_push_CGImage( JSContext *ctx, int handle, float w, float h, int flags)
{
   JSGCRef   object_ref;
   JSValue   object;

   JS_AddGCRef( ctx, &object_ref);

   object_ref.val = mulle_js_new_tagged_object( ctx, MULLE_JS_CANVAS_TAG_IMAGE);
   if( ! JS_IsException( object_ref.val))
   {
      mulle_js_set_number_property( ctx, object_ref.val, "handle", handle);
      mulle_js_set_number_property( ctx, object_ref.val, "width", w);
      mulle_js_set_number_property( ctx, object_ref.val, "height", h);
      mulle_js_set_number_property( ctx, object_ref.val, "flags", flags);
   }

   object = object_ref.val;
   JS_DeleteGCRef( ctx, &object_ref);
   return( object);
}


int   mulle_js_cgimage_of( JSContext *ctx, JSValue value, struct mulle_js_cgimage *p_image)
{
   if( mulle_js_tag_of_object( ctx, value) != MULLE_JS_CANVAS_TAG_IMAGE)
      return( 0);

   p_image->handle = (int) mulle_js_number_property( ctx, value, "handle");
   p_image->width  = mulle_js_number_property( ctx, value, "width");
   p_image->height = mulle_js_number_property( ctx, value, "height");
   p_image->flags  = (int) mulle_js_number_property( ctx, value, "flags");
   return( 1);
}


#define cg_constant_make( def)  { #def, def }

static struct
{
   char  *name;
   int   value;
} cg_constants[] =
{
   cg_constant_make( CARotationDirectionCounterClockWise),
   cg_constant_make( CARotationDirectionClockWise),

   cg_constant_make( CGPathFillStyleSolid),
   cg_constant_make( CGPathFillStyleHole),

   cg_constant_make( CGLineCapButt),
   cg_constant_make( CGLineCapRound),
   cg_constant_make( CGLineCapSquare),
   cg_constant_make( CGLineCapBevel),
   cg_constant_make( CGLineCapMiter),

   cg_constant_make( CGTextAlignLeft),
   cg_constant_make( CGTextAlignCenter),
   cg_constant_make( CGTextAlignRight),
   cg_constant_make( CGTextAlignTop),
   cg_constant_make( CGTextAlignMiddle),
   cg_constant_make( CGTextAlignBottom),
   cg_constant_make( CGTextAlignBaseline),

   cg_constant_make( CGBlendFactorZero),
   cg_constant_make( CGBlendFactorOne),
   cg_constant_make( CGBlendFactorSrcColor),
   cg_constant_make( CGBlendFactorOneMinusSrcColor),
   cg_constant_make( CGBlendFactorDstColor),
   cg_constant_make( CGBlendFactorOneMinusDstColor),
   cg_constant_make( CGBlendFactorSrcAlpha),
   cg_constant_make( CGBlendFactorOneMinusSrcAlpha),
   cg_constant_make( CGBlendFactorDstAlpha),
   cg_constant_make( CGBlendFactorOneMinusDstAlpha),
   cg_constant_make( CGBlendFactorSrcAlphaSaturate),

   cg_constant_make( CGCompositeOperationSourceOver),
   cg_constant_make( CGCompositeOperationSourceIn),
   cg_constant_make( CGCompositeOperationSourceOut),
   cg_constant_make( CGCompositeOperationAtop),
   cg_constant_make( CGCompositeOperationDestinationOver),
   cg_constant_make( CGCompositeOperationDestinationIn),
   cg_constant_make( CGCompositeOperationDestinationOut),
   cg_constant_make( CGCompositeOperationDestinationAtop),
   cg_constant_make( CGCompositeOperationLighter),
   cg_constant_make( CGCompositeOperationCopy),
   cg_constant_make( CGCompositeOperationXOR),
};


void  mulle_js_init_cgcontext_canvas( JSContext *ctx)
{
   JSGCRef   prototype_ref;
   int       i;

   JS_AddGCRef( ctx, &prototype_ref);

   prototype_ref.val = mulle_js_prototype_for_tag( ctx, MULLE_JS_CANVAS_TAG_CONTEXT);
   if( ! JS_IsException( prototype_ref.val))
   {
      mulle_js_define_functions( ctx, prototype_ref.val, CGContext_function_table);

      for( i = 0; CGContext_property_table[ i].name; i++)
         mulle_js_define_accessor( ctx, prototype_ref.val,
                                   CGContext_property_table[ i].name,
                                   CGContext_property_table[ i].getter,
                                   CGContext_property_table[ i].setter);
   }

   prototype_ref.val = mulle_js_prototype_for_tag( ctx, MULLE_JS_CANVAS_TAG_PAINT);
   if( ! JS_IsException( prototype_ref.val))
      mulle_js_define_functions( ctx, prototype_ref.val, CGPaint_function_table);

   prototype_ref.val = mulle_js_prototype_for_tag( ctx, MULLE_JS_CANVAS_TAG_PATH);
   if( ! JS_IsException( prototype_ref.val))
      mulle_js_define_functions( ctx, prototype_ref.val, Path2D_function_table);

   mulle_js_prototype_for_tag( ctx, MULLE_JS_CANVAS_TAG_COLOR);
   mulle_js_prototype_for_tag( ctx, MULLE_JS_CANVAS_TAG_IMAGE);

   JS_DeleteGCRef( ctx, &prototype_ref);
}


void  mulle_js_init_cgcontext_global( JSContext *ctx)
{
   JSValue   null;
   int       i;

   null = mulle_js_lookup_global( ctx, "NULL");
   if( ! JS_IsUndefined( null))
      return;

   for( i = 0; cg_global_function_table[ i].name; i++)
      mulle_js_define_global_function( ctx,
                                       cg_global_function_table[ i].f,
                                       cg_global_function_table[ i].name,
                                       cg_global_function_table[ i].n_args);

   for( i = 0; i < sizeof( cg_constants) / sizeof( cg_constants[ 0]); i++)
      mulle_js_define_global_number( ctx, (double) cg_constants[ i].value,
                                     cg_constants[ i].name);

   mulle_js_define_global_function( ctx, CGColor_function_createRGBf, "cgRGBf", 3);
   mulle_js_define_global_function( ctx, CGColor_function_createRGBAf, "cgRGBAf", 4);
   mulle_js_define_global_function( ctx, CGColor_function_createLerpRGBA, "cgLerpRGBA", 3);
   mulle_js_define_global_function( ctx, CGColor_function_createHSL, "cgHSL", 3);
   mulle_js_define_global_function( ctx, CGColor_function_createFromCString, "CGColorMakeWithUTF8String", 2);

   mulle_js_define_global_function( ctx, global_function_degToRad, "cgDegToRad", 1);
   mulle_js_define_global_function( ctx, global_function_radToDeg, "cgRadToDeg", 1);

   mulle_js_define_global_function( ctx, Path2D_create, "__Path2D_create", 1);
   {
      JSValue   function;

      function = JS_Eval( ctx,
                          "(function( arg) { return( __Path2D_create( arg)); })",
                          49,
                          "<canvas>",
                          JS_EVAL_RETVAL);
      if( ! JS_IsException( function))
         JS_SetPropertyStr( ctx, JS_GetGlobalObject( ctx), "Path2D", function);
   }

   mulle_js_set_number_property( ctx, JS_GetGlobalObject( ctx), "NULL", 0.0);
}
