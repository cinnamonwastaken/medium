// Prints the alias record of a file, as Finder keeps it for a window's background picture: alias <file>
#include <CoreServices/CoreServices.h>
#include <stdio.h>
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
int main(int n, char **a) {
    FSRef f; AliasHandle h = NULL;
    if (n != 2 || FSPathMakeRef((const UInt8 *)a[1], &f, NULL) || FSNewAlias(NULL, &f, &h) || !h) return 1;
    fwrite(*h, 1, GetAliasSize(h), stdout); return 0;
}
