// Passes both rules.
#include <memory>
#include <random>
#include <string>

struct Sensor {
    explicit Sensor(int id) : id(id) {}
    int id;
};

std::string label(const std::string& name, int bed) {
    return name + " bed " + std::to_string(bed);
}

int jitter_ms(std::mt19937& rng) {
    std::uniform_int_distribution<int> dist(0, 49);
    return dist(rng);
}

int sensor_id(int id) {
    auto s = std::make_unique<Sensor>(id);
    return s->id;
}
