package chip8

import "core:fmt"
import "core:time"
import "core:math"
import "core:os"

import rl "vendor:raylib"

memory : [4096]byte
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
    nbRead, errRead := os.read(handleRomFile, memory[512:])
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
