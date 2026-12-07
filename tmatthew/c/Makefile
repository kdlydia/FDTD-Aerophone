TARGET := aerophone
BUILD_DIR := build
CC := gcc
SRC_FILES := $(wildcard *.c)
OBJ_FILES := $(SRC_FILES:%=$(BUILD_DIR)/%.o)
DEP_FILES := $(OBJ_FILES:.o=.d)
LDLIBS=-lm
CFLAGS=-Wall -Wextra

.PHONY: clean

$(BUILD_DIR)/$(TARGET): $(OBJ_FILES)
	$(CC) $(OBJ_FILES) $(LDLIBS) -o $@

$(BUILD_DIR)/%.c.o: %.c
	mkdir -p $(dir $@)
	$(CC) $(CFLAGS) -c $< -o $@

clean:
	rm -r $(BUILD_DIR)

-include $(DEP_FILES)

