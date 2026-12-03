# Run make in the project root. All source and output paths are relative.
SHELL := /bin/sh
.DEFAULT_GOAL := all

CXX ?= g++
MPICXX ?= mpicxx
CPPFLAGS ?=
CXXFLAGS ?= -O2 -std=c++11 -Wall -Wextra
LDFLAGS ?=
LDLIBS ?=
OPENMP_FLAGS ?= -fopenmp
THREAD_FLAGS ?= -pthread

COMMON_OBJ := .build/myMat.o
GENERATE_OBJ := .build/Generate/Generate.o
SERIAL_OBJ := .build/Multiply/Multiply_serial.o
OMP_OBJ := .build/Multiply/Multiply_omp.o
MPI_OBJ := .build/Multiply/Multiply_mpi.o
OBJECTS := $(COMMON_OBJ) $(GENERATE_OBJ) $(SERIAL_OBJ) $(OMP_OBJ) $(MPI_OBJ)

.PHONY: all clean
all: generate serial myomp mympi

generate: $(GENERATE_OBJ) $(COMMON_OBJ)
	$(CXX) $(LDFLAGS) $(THREAD_FLAGS) $^ $(LDLIBS) -o "$@"

serial: $(SERIAL_OBJ) $(COMMON_OBJ)
	$(CXX) $(LDFLAGS) $(THREAD_FLAGS) $^ $(LDLIBS) -o "$@"

myomp: $(OMP_OBJ) $(COMMON_OBJ)
	$(CXX) $(LDFLAGS) $(OPENMP_FLAGS) $(THREAD_FLAGS) $^ $(LDLIBS) -o "$@"

mympi: $(MPI_OBJ) $(COMMON_OBJ)
	$(MPICXX) $(LDFLAGS) $(OPENMP_FLAGS) $(THREAD_FLAGS) $^ $(LDLIBS) -o "$@"

COMPILE_CXX = $(CXX)
$(OMP_OBJ): private VARIANT_FLAGS := $(OPENMP_FLAGS)
$(MPI_OBJ): private COMPILE_CXX = $(MPICXX)
$(MPI_OBJ): private VARIANT_FLAGS := $(OPENMP_FLAGS)
.build/%.o: %.cpp
	mkdir -p "$(dir $@)"
	$(COMPILE_CXX) $(CPPFLAGS) $(CXXFLAGS) $(VARIANT_FLAGS) $(THREAD_FLAGS) -MMD -MP -c "$<" -o "$@"

# Remove only named build products; matrices and results are never deleted.
clean:
	$(RM) $(OBJECTS) $(OBJECTS:.o=.d) generate serial myomp mympi

-include $(OBJECTS:.o=.d)
