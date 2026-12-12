// A test that passes in a normal build and fails under ASan/UBSan:
// c++ -std=c++17 -fsanitize=address,undefined -fno-sanitize-recover=all -g bad_test.cpp && ./a.out
#include <cassert>
#include <climits>

int average_of_last(const int* readings, int count, int window) {
    int sum = 0;
    for (int i = count - window; i <= count; ++i) {  // off by one: reads readings[count]
        sum += readings[i];
    }
    return sum / window;
}

int scale(int value) { return value * 1000; }        // overflows for large readings

int main() {
    int* readings = new int[4]{97, 98, 96, 99};
    int avg = average_of_last(readings, 4, 2);
    delete[] readings;
    assert(avg > 0);
    volatile int big = INT_MAX / 10;
    return scale(big) > 0 ? 0 : 0;
}
