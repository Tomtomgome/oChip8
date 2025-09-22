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

// INPUT

keyStates : [16]bool
latched : [16]bool
waitForKeyPressedRegister : i8 = -1

update_input :: proc()
{
    keyStates[0x1] = rl.IsKeyDown(rl.KeyboardKey.ONE)   // 1
    keyStates[0x2] = rl.IsKeyDown(rl.KeyboardKey.TWO)   // 2
    keyStates[0x3] = rl.IsKeyDown(rl.KeyboardKey.THREE) // 3
    keyStates[0xC] = rl.IsKeyDown(rl.KeyboardKey.FOUR)  // C
    keyStates[0x4] = rl.IsKeyDown(rl.KeyboardKey.Q)     // 4
    keyStates[0x5] = rl.IsKeyDown(rl.KeyboardKey.W)     // 5
    keyStates[0x6] = rl.IsKeyDown(rl.KeyboardKey.E)     // 6
    keyStates[0xD] = rl.IsKeyDown(rl.KeyboardKey.R)     // D
    keyStates[0x7] = rl.IsKeyDown(rl.KeyboardKey.A)     // 7
    keyStates[0x8] = rl.IsKeyDown(rl.KeyboardKey.S)     // 8
    keyStates[0x9] = rl.IsKeyDown(rl.KeyboardKey.D)     // 9
    keyStates[0xE] = rl.IsKeyDown(rl.KeyboardKey.F)     // E
    keyStates[0xA] = rl.IsKeyDown(rl.KeyboardKey.Z)     // A
    keyStates[0x0] = rl.IsKeyDown(rl.KeyboardKey.X)     // 0
    keyStates[0xB] = rl.IsKeyDown(rl.KeyboardKey.C)     // B
    keyStates[0xF] = rl.IsKeyDown(rl.KeyboardKey.V)     // F
}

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
TARGET_FPS :: 60
SCREEN_WIDTH :: 64
SCREEN_HEIGHT :: 32
PIXELS_PER_PIXEL :: 16

screenPixels : [SCREEN_HEIGHT][SCREEN_WIDTH]bool

init_graphics :: proc()
{
    rl.InitWindow(SCREEN_WIDTH*PIXELS_PER_PIXEL, SCREEN_HEIGHT * PIXELS_PER_PIXEL, "oChip8 emulator")
    rl.SetTargetFPS(TARGET_FPS)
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
    x := x
    for i in 0..=7
    {
        if x >= SCREEN_WIDTH
        {
            x = SCREEN_WIDTH -1
        }
        screenByte <<= 1
        screenByte |= 1 if screenPixels[y][x] else 0
        x += 1
    }
    return
}

set_screenByte :: proc(x, y: u8, b: byte)
{
    x := x
    b := b
    for i in 0..=7
    {
        if x >= SCREEN_WIDTH
        {
            break
        }
        screenPixels[y][x] = b & 0b10000000 == 0b10000000
        x += 1
        b <<= 1
    }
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
INSTRUCTION_PER_FRAMES :: DECODE_FREQUENCY / TARGET_FPS

init_interpreterFont :: proc()
{
    spriteNumber := 0
    sprite := slice.reinterpret([]u64, memory[spriteNumber*5:spriteNumber*5+8])
    sprite[0] = 0x000000F0909090F0 // 0
    spriteNumber = 1
    sprite = slice.reinterpret([]u64, memory[spriteNumber*5:spriteNumber*5+8])
    sprite[0] = 0x0000007020206020 // 1
    spriteNumber = 2
    sprite = slice.reinterpret([]u64, memory[spriteNumber*5:spriteNumber*5+8])
    sprite[0] = 0x000000F080F010F0 // 2
    spriteNumber = 3
    sprite = slice.reinterpret([]u64, memory[spriteNumber*5:spriteNumber*5+8])
    sprite[0] = 0x000000F010F010F0 // 3
    spriteNumber = 4
    sprite = slice.reinterpret([]u64, memory[spriteNumber*5:spriteNumber*5+8])
    sprite[0] = 0x0000001010F09090 // 4
    spriteNumber = 5
    sprite = slice.reinterpret([]u64, memory[spriteNumber*5:spriteNumber*5+8])
    sprite[0] = 0x000000F010F080F0 // 5
    spriteNumber = 6
    sprite = slice.reinterpret([]u64, memory[spriteNumber*5:spriteNumber*5+8])
    sprite[0] = 0x000000F090F080F0 // 6
    spriteNumber = 7
    sprite = slice.reinterpret([]u64, memory[spriteNumber*5:spriteNumber*5+8])
    sprite[0] = 0x00000040402010F0 // 7
    spriteNumber = 8
    sprite = slice.reinterpret([]u64, memory[spriteNumber*5:spriteNumber*5+8])
    sprite[0] = 0x000000F090F090F0 // 8
    spriteNumber = 9
    sprite = slice.reinterpret([]u64, memory[spriteNumber*5:spriteNumber*5+8])
    sprite[0] = 0x000000F010F090F0 // 9
    spriteNumber = 10
    sprite = slice.reinterpret([]u64, memory[spriteNumber*5:spriteNumber*5+8])
    sprite[0] = 0x0000009090F090F0 // A
    spriteNumber = 11
    sprite = slice.reinterpret([]u64, memory[spriteNumber*5:spriteNumber*5+8])
    sprite[0] = 0x000000E090E090E0 // B
    spriteNumber = 12
    sprite = slice.reinterpret([]u64, memory[spriteNumber*5:spriteNumber*5+8])
    sprite[0] = 0x000000F0808080F0 // C
    spriteNumber = 13
    sprite = slice.reinterpret([]u64, memory[spriteNumber*5:spriteNumber*5+8])
    sprite[0] = 0x000000E0909090E0 // D
    spriteNumber = 14
    sprite = slice.reinterpret([]u64, memory[spriteNumber*5:spriteNumber*5+8])
    sprite[0] = 0x000000F080F080F0 // E
    spriteNumber = 15
    sprite = slice.reinterpret([]u64, memory[spriteNumber*5:spriteNumber*5+8])
    sprite[0] = 0x0000008080F080F0 // F

}

Instruction_nnn :: bit_field u16
{
    nnn: u16 | 12,
    n0:  u8 | 4
}

Instruction_xkk :: bit_field u16
{
    kk: u8 | 8,
    x:  u8 | 4,
    n0: u8 | 4
}

Instruction_xyn :: bit_field u16
{
    n:  u8 | 4,
    y:  u8 | 4,
    x:  u8 | 4,
    n0: u8 | 4
}

Instruction :: struct #raw_union
{
    raw: u16,
    using innn: Instruction_nnn,
    using ixkk: Instruction_xkk,
    using ixyn: Instruction_xyn
}

fetch :: proc() -> (i: Instruction)
{
    valid : bool
    i.raw, valid = endian.get_u16(memory[registerPC:], .Big)
    if !valid
    {
        fmt.println("Warning : Could not fetch instruction properly")
    }
    return
}

decode :: proc(i: Instruction)
{
    switch i.innn.n0
    {
    case 0x0:
        if i.raw == 0x00E0
        {
            CLS()
        }
        else if i.raw == 0x00EE
        {
            RET()
        }
        else
        {
            SYS_ADDR(i.nnn)
        }
    case 0x1:
        JP_ADDR(i.nnn)
        return // Don't increment program counter
    case 0x2:
        CALL_ADDR(i.nnn)
        return // Don't increment program counter
    case 0x3:
        SE_VX_BYTE(i.x, i.kk)
    case 0x4:
        SNE_VX_BYTE(i.x, i.kk)
    case 0x5:
        SE_VX_VY(i.x, i.y)
    case 0x6:
        LD_VX_BYTE(i.x, i.kk)
    case 0x7:
        ADD_VX_BYTE(i.x, i.kk)
    case 0x8:
        switch i.n
        {
        case 0x0:
            LD_VX_VY(i.x, i.y)
        case 0x1:
            OR_VX_VY(i.x, i.y)
        case 0x2:
            AND_VX_VY(i.x, i.y)
        case 0x3:
            XOR_VX_VY(i.x, i.y)
        case 0x4:
            ADD_VX_VY(i.x, i.y)
        case 0x5:
            SUB_VX_VY(i.x, i.y)
        case 0x6:
            SHR_VX_VY(i.x, i.y)
        case 0x7:
            SUBN_VX_VY(i.x, i.y)
        case 0xE:
            SHL_VX_VY(i.x, i.y)
        case:
            fmt.println("Unknowed instruction !")
        }
    case 0x9:
        SNE_VX_VY(i.x, i.y)
    case 0xA:
        LD_I_ADDR(i.nnn)
    case 0xB:
        JP_V0_ADDR(i.nnn)
        return // Don't increment program counter
    case 0xC:
        RND_VX_BYTE(i.x, i.kk)
    case 0xD:
        DRW_VX_VY_N(i.x, i.y, i.n)
    case 0xE:
        if i.kk == 0x9E
        {
            SKP_VX(i.x)
        }
        else if i.kk == 0xA1
        {
            SKNP_VX(i.x)
        }
        else
        {
            fmt.println("Unknowed instruction !")
        }
    case 0xF:
        switch i.kk
        {
        case 0x07:
            LD_VX_DT(i.x)
        case 0x0A:
            LD_VX_K(i.x)
        case 0x15:
            LD_DT_VX(i.x)
        case 0x18:
            LD_ST_VX(i.x)
        case 0x1E:
            ADD_I_VX(i.x)
        case 0x29:
            LD_F_VX(i.x)
        case 0x33:
            LD_B_VX(i.x)
        case 0x55:
            LD_I_VX(i.x)
        case 0x65:
            LD_VX_I(i.x)
        case:
            fmt.println("Unknowed instruction !")
        }
    }
    increment_programCounter()
    return
}

increment_programCounter :: proc()
{
    registerPC = registerPC + 2
}

// Instruction set
SYS_ADDR :: proc(addr: u16)
{
    fmt.println("SYS_ADDR :", addr)
    // Do nothing
}

CLS :: proc()
{
    fmt.println("CLS")
    clear_pixels()
}

RET :: proc()
{
    fmt.println("RET :", registerSP, registerPC)
    registerSP = registerSP - 1
    registerPC = stack[registerSP]
}

JP_ADDR :: proc(addr: u16)
{
    fmt.println("JP_ADDR :", addr)
    registerPC = addr
}

CALL_ADDR :: proc(addr: u16)
{
    fmt.println("CALL_ADDR :", addr)
    stack[registerSP] = registerPC
    registerSP = registerSP + 1
    registerPC = addr
}

SE_VX_BYTE :: proc(vx: u8, b: byte)
{
    fmt.println("SE_VX_BYTE :", vx, b)
    if registers[vx] == b
    {
        increment_programCounter()
    }
}

SNE_VX_BYTE :: proc(vx: u8, b: byte)
{
    fmt.println("SNE_VX_BYTE :", vx, b)
    if registers[vx] != b
    {
        increment_programCounter()
    }
}

SE_VX_VY :: proc(vx, vy : u8)
{
    fmt.println("SE_VX_VY :", vx, vy)
    if registers[vx] == registers[vy]
    {
        increment_programCounter()
    }
}

LD_VX_BYTE :: proc(vx: u8, b: byte)
{
    fmt.println("LD_VX_BYTE :", vx, b)
    registers[vx] = b
}

ADD_VX_BYTE :: proc(vx: u8, b: byte)
{
    fmt.println("ADD_VX_BYTE", vx, b)
    registers[vx] = registers[vx] + b
}

LD_VX_VY :: proc(vx, vy : u8)
{
    fmt.println("LD_VX_VY :", vx, vy)
    registers[vx] = registers[vy]
}

OR_VX_VY :: proc(vx, vy : u8)
{
    fmt.println("OR_VX_VY :", vx, vy)
    registers[vx] = registers[vx] | registers[vy]
    registers[0xF] = 0
}

AND_VX_VY :: proc(vx, vy : u8)
{
    fmt.println("AND_VX_VY :", vx, vy)
    registers[vx] = registers[vx] & registers[vy]
    registers[0xF] = 0
}

XOR_VX_VY :: proc(vx, vy : u8)
{
    fmt.println("XOR_VX_VY :", vx, vy)
    registers[vx] = registers[vx] ~ registers[vy]
    registers[0xF] = 0
}

ADD_VX_VY :: proc(vx, vy : u8)
{
    fmt.println("ADD_VX_VY :", vx, vy)
    result : u16 = u16(registers[vx]) + u16(registers[vy])
    registers[vx] = u8(result)
    registers[0xF] = 1 if result > 255 else 0
}

SUB_VX_VY :: proc(vx, vy : u8)
{
    fmt.println("SUB_VX_VY :", vx, vy)
    flag := registers[vx] >= registers[vy]
    registers[vx] = registers[vx] - registers[vy]
    registers[0xF] = 1 if flag else 0
}

SHR_VX_VY :: proc(vx, vy: u8)
{
    fmt.println("SHR_VX", vx)
    flag := registers[vy] & 0x01 == 1
    registers[vx] = registers[vy] >> 1
    registers[0xF] = 1 if flag else 0
}

SUBN_VX_VY :: proc(vx, vy : u8)
{
    fmt.println("SUBN_VX_VY :", vx, vy)
    flag := registers[vy] >= registers[vx]
    registers[vx] = registers[vy] - registers[vx]
    registers[0xF] = 1 if flag else 0
}

SHL_VX_VY :: proc(vx, vy: u8)
{
    fmt.println("SHL_VX :", vx)
    flag := (registers[vy] & 0x80) == 0x80
    registers[vx] = registers[vy] << 1
    registers[0xF] = 1 if flag else 0
}

SNE_VX_VY :: proc(vx, vy : u8)
{
    fmt.println("SNE_VX_VY :", vx, vy)
    if registers[vx] != registers[vy]
    {
        increment_programCounter()
    }
}

LD_I_ADDR :: proc(addr: u16)
{
    fmt.println("LD_I_ADDR :", addr)
    registerI = addr
}

JP_V0_ADDR :: proc(addr: u16)
{
    fmt.println("JP_V0_ADDR", addr)
    registerPC = addr + u16(registers[0])
}

RND_VX_BYTE :: proc(vx: u8, b: byte)
{
    fmt.println("RND_VX_BYTE :", vx, b)
    randNum : u8
    nbRead := rand.read(slice.bytes_from_ptr(&randNum, 1))
    registers[vx] = randNum & b
}

spriteWasDrawn := false
DRW_VX_VY_N :: proc(vx, vy: u8, n: byte)
{
    fmt.println("DRW_VX_VY_N :", vx, vy, n)
    registers[0xF] = 0
    collision := false
    coordY := registers[vy] % SCREEN_HEIGHT
    coordX := registers[vx] % SCREEN_WIDTH
    n := min(n, SCREEN_HEIGHT - coordY)
    for i in 0..<n
    {
        collision |= set_byte(coordX, coordY, memory[registerI + u16(i)])
        coordY += 1
    }
    registers[0xF] = 1 if collision else 0
    spriteWasDrawn = true
}

SKP_VX :: proc(vx: u8)
{
    fmt.println("SKP_VX :", vx)
    if keyStates[registers[vx]]
    {
        increment_programCounter()
    }
}

SKNP_VX :: proc(vx: u8)
{
    fmt.println("SKNP_VX :", vx)
    if !keyStates[registers[vx]]
    {
        increment_programCounter()
    }
}

LD_VX_DT :: proc(vx: u8)
{
    fmt.println("LD_VX_DT :", vx)
    registers[vx] = registerDelayTimer
}

LD_VX_K :: proc(vx: u8)
{
    fmt.println("LD_VX_K :", vx)
    waitForKeyPressedRegister = i8(vx)
    latched = {}
}

LD_DT_VX :: proc(vx: u8)
{
    fmt.println("LD_DT_VX :", vx)
    registerDelayTimer = registers[vx]
}

LD_ST_VX :: proc(vx: u8)
{
    fmt.println("LD_ST_VX :", vx)
    registerSoundTimer = registers[vx]
}

ADD_I_VX :: proc(vx: u8)
{
    fmt.println("ADD_I_VX :", vx)
    registerI = registerI + u16(registers[vx])
}

LD_F_VX :: proc(vx: u8)
{
    fmt.println("LD_F_VX :", vx)
    registerI = u16(registers[vx] * 5)
}

LD_B_VX :: proc(vx: u8)
{
    fmt.println("LD_B_VX :", vx)
    vxValue := registers[vx]
    memory[registerI + 2] = vxValue % 10
    vxValue /= 10
    memory[registerI + 1] = vxValue % 10
    vxValue /= 10
    memory[registerI] = vxValue % 10
}

LD_I_VX :: proc(vx: u8)
{
    fmt.println("LD_I_VX :", vx)
    for i in 0..=vx
    {
        memory[registerI] = registers[i]
        registerI += 1
    }
}

LD_VX_I :: proc(vx: u8)
{
    fmt.println("LD_VX_I :", vx)
    for i in 0..=vx
    {
        registers[i] = memory[registerI]
        registerI += 1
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

    update_audio(false)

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

    init_interpreterFont()
    registerPC = 0x200

    for !rl.WindowShouldClose()
    {
        update_input()

        if registerDelayTimer > 0
        {
            registerDelayTimer -= 1
        }
        if registerSoundTimer > 0
        {
            registerSoundTimer -= 1
        }

        for iCount in 0..<INSTRUCTION_PER_FRAMES
        {
            if spriteWasDrawn || waitForKeyPressedRegister >= 0
            {
                break
            }
            i := fetch()
            decode(i)
        }
        if spriteWasDrawn
        {
            spriteWasDrawn = false
        }


        if waitForKeyPressedRegister >= 0
        {
            for key in 0x0..=0xF
            {
                if latched[key] && !keyStates[key]
                {
                    registers[waitForKeyPressedRegister] = u8(key)
                    waitForKeyPressedRegister = -1
                    break
                }
                latched[key] = keyStates[key]
            }
        }

        update_audio(registerSoundTimer > 0)

        rl.BeginDrawing()
        rl.ClearBackground({0, 0, 0, 255})
        update_screen()
        rl.EndDrawing()
    }
}
