#include <stdio.h>
#include <string.h>

int main(int argc, char **argv) {
    char text[16];
    if (argc != 2 || strlen(argv[1]) >= sizeof text)
        return 1;
    strcpy(text, argv[1]);
    return strcmp(text, "Vinix") || puts(text) < 0;
}
