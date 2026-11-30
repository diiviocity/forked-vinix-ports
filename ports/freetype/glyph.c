/* Exercise the installed BDF driver and the bitmap returned to a font client. */
#include <ft2build.h>
#include FT_FREETYPE_H

int main(void)
{
    static const unsigned char font[] =
        "STARTFONT 2.1\nFONT -vinix-test-medium-r-normal--8-80-72-72-c-80-iso10646-1\n"
        "SIZE 8 72 72\nFONTBOUNDINGBOX 8 8 0 0\n"
        "STARTPROPERTIES 4\nFONT_ASCENT 8\nFONT_DESCENT 0\n"
        "CHARSET_REGISTRY \"ISO10646\"\nCHARSET_ENCODING \"1\"\nENDPROPERTIES\n"
        "CHARS 1\nSTARTCHAR A\nENCODING 65\nSWIDTH 1000 0\nDWIDTH 8 0\n"
        "BBX 8 8 0 0\nBITMAP\n18\n24\n42\n7E\n42\n42\n42\n00\nENDCHAR\nENDFONT\n";
    FT_Library library;
    FT_Face face;
    if (FT_Init_FreeType(&library) ||
        FT_New_Memory_Face(library, font, sizeof(font) - 1, 0, &face) ||
        FT_Select_Size(face, 0) || !FT_Get_Char_Index(face, 'A') ||
        FT_Load_Char(face, 'A', FT_LOAD_RENDER))
        return 1;
    const FT_Bitmap *bitmap = &face->glyph->bitmap;
    int failed = bitmap->rows != 8 || bitmap->width != 8 ||
                 bitmap->pixel_mode != FT_PIXEL_MODE_MONO || bitmap->buffer[0] != 0x18;
    FT_Done_Face(face);
    FT_Done_FreeType(library);
    return failed;
}
