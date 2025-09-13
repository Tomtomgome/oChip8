package chip8

import "core:fmt"
import "core:time"
import "core:math"
import "core:math/rand"
import "core:os"
import "core:encoding/endian"
import "core:slice"

import rl "vendor:raylib"

memory : [4096]byte
stack : [16]u16
registers : [16]byte
registerI : u16
registerSoundTimer : byte
registerDelayTimer : byte
registerPC : u16
registerSP : u8

// AUDIO
SAMPLE_RATE :: 48000
SAMPLE_SIZE :: 32
NUM_CHANNELS :: 1

FREQUENCY :: 880.0
AMPLITUDE :: 0.5


AudioContext :: struct {
    phase: f32,
    phase_increment: f32,
}

stream: rl.AudioStream
ctx : AudioContext

get_bipSound :: proc "c" (bufferData: rawptr, frames: u32)
{
    data: []f32 = (cast([^]f32) bufferData)[:frames]

    for i in 0..<frames
    {
        data[i] = AMPLITUDE * math.sin_f32(ctx.phase)
        ctx.phase += ctx.phase_increment
    }
}

init_audio :: proc()
{
    ctx = AudioContext {
        0.0,
        FREQUENCY * 2.0 * math.PI / f32(SAMPLE_RATE) 
    }

    rl.InitAudioDevice()
    stream = rl.LoadAudioStream(SAMPLE_RATE, SAMPLE_SIZE, NUM_CHANNELS)
    rl.SetAudioStreamCallback(stream, get_bipSound)
    rl.PlayAudioStream(stream)
}

deinit_audio :: proc()
{
    rl.StopAudioStream(stream)
    rl.UnloadAudioStream(stream)
    rl.CloseAudioDevice()
}

update_audio :: proc(on: bool)
{
    if on
    {
        rl.ResumeAudioStream(stream)
    }
    else
    {
        rl.PauseAudioStream(stream)
    }
}

// GRAPHICS
SCREEN_WIDTH :: 64
SCREEN_HEIGHT :: 32
PIXELS_PER_PIXEL :: 16

screenPixels : [SCREEN_HEIGHT][SCREEN_WIDTH]bool

init_graphics :: proc()
{
    rl.InitWindow(SCREEN_WIDTH*PIXELS_PER_PIXEL, SCREEN_HEIGHT * PIXELS_PER_PIXEL, "oChip8 emulator")
}

deinit_graphics :: proc()
{
    rl.CloseWindow()
}

clear_pixels :: proc()
{
    for y in 0..<SCREEN_HEIGHT
    {
        for x in 0..<SCREEN_WIDTH
        {
            screenPixels[y][x] = false
        }
    }
}

get_screenByte :: proc(x, y: u8) -> (screenByte: byte)
{
    lx := x
    screenByte |= 1 if screenPixels[y][lx] else 0
    screenByte <<= 1
    lx += 1
    screenByte |= 1 if screenPixels[y][lx] else 0
    screenByte <<= 1
    lx += 1
    screenByte |= 1 if screenPixels[y][lx] else 0
    screenByte <<= 1
    lx += 1
    screenByte |= 1 if screenPixels[y][lx] else 0
    screenByte <<= 1
    lx += 1
    screenByte |= 1 if screenPixels[y][lx] else 0
    screenByte <<= 1
    lx += 1
    screenByte |= 1 if screenPixels[y][lx] else 0
    screenByte <<= 1
    lx += 1
    screenByte |= 1 if screenPixels[y][lx] else 0
    screenByte <<= 1
    lx += 1
    screenByte |= 1 if screenPixels[y][lx] else 0
    return
}

set_screenByte :: proc(x, y: u8, b: byte)
{
    x := x + 7
    b := b
    screenPixels[y][x] = b & 0x1 == 1
    x -= 1
    b >>= 1
    screenPixels[y][x] = b & 0x1 == 1
    x -= 1
    b >>= 1
    screenPixels[y][x] = b & 0x1 == 1
    x -= 1
    b >>= 1
    screenPixels[y][x] = b & 0x1 == 1
    x -= 1
    b >>= 1
    screenPixels[y][x] = b & 0x1 == 1
    x -= 1
    b >>= 1
    screenPixels[y][x] = b & 0x1 == 1
    x -= 1
    b >>= 1
    screenPixels[y][x] = b & 0x1 == 1
    x -= 1
    b >>= 1
    screenPixels[y][x] = b & 0x1 == 1
}

set_byte :: proc(x, y: u8, b: byte) -> (collision: bool)
{
    screenByte := get_screenByte(x, y)
    newScreenByte := screenByte ~ b
    collision = true if newScreenByte != screenByte | b else false
    set_screenByte(x, y, newScreenByte)
    return
}

update_screen :: proc()
{
    for y in 0..<SCREEN_HEIGHT
    {
        for x in 0..<SCREEN_WIDTH
        {
            if screenPixels[y][x]
            {
                rl.DrawRectangle(i32(x*PIXELS_PER_PIXEL), i32(y*PIXELS_PER_PIXEL), PIXELS_PER_PIXEL, PIXELS_PER_PIXEL, rl.RAYWHITE)
            }
        }
    }
}

// INTERPRETER
DECODE_FREQUENCY :: 1000 // Hz

Instruction :: bit_field u16
{
    n1: u8 | 4,
    n2: u8 | 4,
    n3: u8 | 4,
    n4: u8 | 4
}

fetch :: proc() -> (i: Instruction)
{
    valid : bool
    res : u16
    res, valid = endian.get_u16(memory[registerPC:], .Little)
    if !valid
    {
        fmt.println("Warning : Could not fetch instruction properly")
    }
    i = Instruction(res)
    return
}

decode :: proc(i: Instruction)
{
}

increment_programCounter :: proc()
{
    registerPC = registerPC + 1
}

// Instruction set
SYS_ADDR :: proc(addr: u16)
{
    // Do nothing
}

CLS :: proc()
{
    clear_pixels()
}

RET :: proc()
{
    registerSP = registerSP - 1
    registerPC = stack[registerSP]
}

JP_ADDR :: proc(addr: u16)
{
    registerPC = addr
}

CALL_ADDR :: proc(addr: u16)
{
    stack[registerSP] = registerPC
    registerSP = registerSP + 1
    registerPC = addr
}

SE_VX_BYTE :: proc(vx: u8, b: byte)
{
    if registers[vx] == b
    {
        increment_programCounter()
    }
}

SNE_VX_BYTE :: proc(vx: u8, b: byte)
{
    if registers[vx] != b
    {
        increment_programCounter()
    }
}

SE_VX_VY :: proc(vx, vy : u8)
{
    if registers[vx] == registers[vy]
    {
        increment_programCounter()
    }
}

LD_VX_BYTE :: proc(vx: u8, b: byte)
{
    registers[vx] = b
}

ADD_VX_BYTE :: proc(vx: u8, b: byte)
{
    registers[vx] = registers[vx] + b
}

LD_VX_VY :: proc(vx, vy : u8)
{
    registers[vx] = registers[vy]
}

OR_VX_VY :: proc(vx, vy : u8)
{
    registers[vx] = registers[vx] | registers[vy]
}

AND_VX_VY :: proc(vx, vy : u8)
{
    registers[vx] = registers[vx] & registers[vy]
}

XOR_VX_VY :: proc(vx, vy : u8)
{
    registers[vx] = registers[vx] ~ registers[vy]
}

ADD_VX_VY :: proc(vx, vy : u8)
{
    result : u16 = u16(registers[vx]) + u16(registers[vy])
    if result > 255
    {
        registers[15] = 1
    }
    else
    {
        registers[15] = 0
    }
    registers[vx] = u8(result & 0x0F)
}

SUB_VX_VY :: proc(vx, vy : u8)
{
    registers[15] = 1 if registers[vx] > registers[vy] else 0
    registers[vx] = registers[vx] - registers[vy]
}

SHR_VX :: proc(vx: u8)
{
    registers[15] = 1 if registers[vx] & 0x01 == 1 else 0
    registers[vx] = registers[vx] >> 1
}

SUBN_VX_VY :: proc(vx, vy : u8)
{
    registers[15] = 1 if registers[vy] > registers[vx] else 0
    registers[vx] = registers[vy] - registers[vx]
}

SHL_VX :: proc(vx: u8)
{
    registers[15] = 1 if registers[vx] & 0x80 == 1 else 0
    registers[vx] = registers[vx] << 1
}

SNE_VX_VY :: proc(vx, vy : u8)
{
    if registers[vx] != registers[vy]
    {
        increment_programCounter()
    }
}

LD_I_ADDR :: proc(addr: u16)
{
    registerI = addr
}

JP_V0_ADDR :: proc(addr: u16)
{
    registerPC = addr + u16(registers[0])
}

RND_VX_BYTE :: proc(vx: u8, b: byte)
{
    randNum : u8
    nbRead := rand.read(slice.bytes_from_ptr(&randNum, 1))
    registers[vx] = randNum & b
}

DRW_VX_VY_N :: proc(vx, vy: u8, n: byte)
{
    registers[15] = 0
    for i in 0..<n
    {
        registers[15] = 1 if set_byte(vx, vy + i, memory[registerI + u16(i)]) else 0
    }
}



main :: proc()
{
    if len(os.args) == 1
    {
        fmt.println("No input file, please specify a chip8 rom to load")
        return
    }
    handleRomFile, errOpen := os.open(os.args[1])
    if errOpen != os.ERROR_NONE
    {
        fmt.println("Could not open specified file")
        return
    }
    defer os.close(handleRomFile)
    nbRead, errRead := os.read(handleRomFile, memory[0x200:])
    if errRead != os.ERROR_NONE
    {
        fmt.println("Could not read specified file")
    }

    init_graphics()
    defer deinit_graphics()
    init_audio()
    defer deinit_audio()

    update_audio(true)

    for y in 0..<SCREEN_HEIGHT
    {
        for x in 0..<SCREEN_WIDTH
        {
            if x % 2 != y % 2
            {
                screenPixels[y][x] = true
            }
        }
    }

    for !rl.WindowShouldClose()
    {
        rl.BeginDrawing()
        rl.ClearBackground({0, 0, 0, 255})
        update_screen()
        rl.EndDrawing()
    }
}
