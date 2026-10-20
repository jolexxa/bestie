#include <stdio.h>
#include <stdlib.h>

int main(int argc, char **argv) {
    int *values = malloc(sizeof(int) * 16);
    for (int i = 0; i < 16; i++) {
        values[i] = i * i;
    }
    printf("%d\n", values[15]);
    free(values);
    return 0;
}
