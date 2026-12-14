// Flagged by cpp-banned-c-functions and cpp-no-raw-new-delete (../../ast-grep/rules).
#include <cstdio>
#include <cstdlib>
#include <cstring>

struct Sensor {
    explicit Sensor(int id) : id(id) {}
    int id;
};

void label(char* out, const char* name, int bed) {
    std::strcpy(out, name);           // no bound on out
    sprintf(out + std::strlen(out), " bed %d", bed);
}

int jitter_ms() { return rand() % 50; }

int sensor_id(int id) {
    Sensor* s = new Sensor(id);       // leaks if anything below throws
    int result = s->id;
    delete s;
    return result;
}
