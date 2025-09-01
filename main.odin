package chip8

import "core:fmt"

memory : [4096]byte
registers : [16]byte
registerI : u16
registerSoundTimer : byte
registerDelayTimer : byte

main :: proc()
{
	fmt.println("This will be a chip 8 emulator!")
}
