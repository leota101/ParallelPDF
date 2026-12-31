"""Optional local text OCR. Page segmentation never depends on it."""
import asyncio
import re
from geometry import Row


class LocalOCR:
    def __init__(self):
        self.engine = None
        self.errors = 0
        self.unavailable = False

    def __call__(self,page,rows):
        try:
            if self.unavailable:
                self.errors+=1
                return []
            return asyncio.run(self.read(page,rows))
        except Exception:
            self.errors+=1
            self.unavailable = self.engine is None
            return []

    async def read(self,page,rows):
        from winrt.windows.media.ocr import OcrEngine
        from winrt.windows.globalization import Language
        from winrt.windows.graphics.imaging import SoftwareBitmap, BitmapPixelFormat
        from pypdfium2 import raw
        if self.engine is None:
            self.engine = OcrEngine.try_create_from_language(Language("en-US"))
            if self.engine is None:
                self.engine = OcrEngine.try_create_from_user_profile_languages()
            if self.engine is None:
                raise RuntimeError("missing Windows OCR pack")
        w,h = page.get_size()
        scale = min(2.6,(OcrEngine.max_image_dimension-1)/max(w,h))
        image = page.render(scale=scale,draw_annots=False,may_draw_forms=False,force_bitmap_format=raw.FPDFBitmap_BGRA)
        try:
            bitmap = SoftwareBitmap.create_copy_from_buffer(bytes(image.buffer),BitmapPixelFormat.BGRA8,image.width,image.height)
            try:
                result = await self.engine.recognize_async(bitmap)
            finally:
                bitmap.close()
        finally:
            image.close()
        found = []
        for line in result.lines:
            if not re.search("[A-Za-z]{3}",line.text):
                continue
            words = [word.bounding_rect for word in line.words]
            if not words:
                continue
            x,y = min(a.x for a in words)/scale,min(a.y for a in words)/scale
            r,b = max(a.x+a.width for a in words)/scale,max(a.y+a.height for a in words)/scale
            if any(g.x<r and g.r>x and g.y<b and g.b>y for g in rows):
                continue
            if not 3<b-y<35:
                continue
            found.append(Row(line.text,x,y,r,b,b,(b-y)*1.16,label=bool(rows)))
        return found
