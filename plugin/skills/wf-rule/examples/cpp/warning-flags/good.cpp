// Builds clean with the flags in warnings.cmake.
#include <cstdint>
#include <vector>

class PressureLimit {
public:
    explicit PressureLimit(int limit) : limit_(limit) {}
    int stored() const { return limit_; }
    bool exceeds(int reading) const { return reading > limit_; }

private:
    int limit_;
};

int count_over(const std::vector<int>& readings, int limit) {
    int count = 0;
    for (const int reading : readings) {
        if (reading > limit) {
            ++count;
        }
    }
    return count;
}
