package move_square4

import "core:fmt"
import "core:c"
import "core:strings"
import sdl "vendor:sdl3"
import "core:mem"
import "base:runtime"
import "core:math/rand"

track: mem.Tracking_Allocator

window:^sdl.Window
renderer:^sdl.Renderer
frame:u32
gs:: 8
tiles::40
w: [2]c.int = {8*tiles,8*tiles}

pos: [2]i32 = {6,6}
move_dir: dir = nil
old_dir: dir = nil
move_progress: i32 = 0
ice:bool=true
dir :: enum{
	up = 1,
	right = 2,
	down = 3,
	left = 4,
}

keys_held : bit_set[dir]

dir_v := [dir][2]i32{
	.up		= {0, -1},
	.right	= {1, 0},
	.down 	= {0, 1},
	.left	= {-1, 0},
}

dq:dir_buf
dir_buf :: struct {
	data:     [4]dir,
	count:    int,
	presence: bit_set[dir],
}

GRID_SIZE :: 40

Tile :: enum u8 {
	Empty = 0,
	Wall  = 1,
}
level: [GRID_SIZE][GRID_SIZE]Tile
goal: [2]int
next_level: bool
generate_level :: proc() {
	next_level = false
    goal = {rand.int_range(1, 38), rand.int_range(1, 38)}

    for y in 0..<GRID_SIZE {
        for x in 0..<GRID_SIZE {
            is_edge := (x == 0 || x == GRID_SIZE - 1 || y == 0 || y == GRID_SIZE - 1)
            if is_edge {
                level[y][x] = .Wall
            } else if rand.float32() < 0.3 {
                level[y][x] = .Wall
            } else {
                level[y][x] = .Empty
            }
        }
    }
    level[pos.y][pos.x] = .Empty
    if move_dir != nil {
        mpos := pos + dir_v[move_dir]
        if mpos.x >= 0 && mpos.x < GRID_SIZE && mpos.y >= 0 && mpos.y < GRID_SIZE {
            level[mpos.y][mpos.x] = .Empty
        }
    }
    level[goal.y][goal.x] = .Empty
}

empty_in_level :: proc(d: [2]i32) -> bool{
	new_d := pos + d
	if new_d.x >= 0 && new_d.x < GRID_SIZE && new_d.y >= 0 && new_d.y < GRID_SIZE {
		if level[new_d.y][new_d.x] == .Empty {
			return true
		}
	}
	return false
}

main :: proc(){
	mem.tracking_allocator_init(&track, context.temp_allocator)
	context.temp_allocator = mem.tracking_allocator(&track)
	context.allocator = context.temp_allocator 

	defer{
		if len(track.allocation_map) > 0 {
			fmt.eprintf("=== %v allocations not freed: ===\n", len(track.allocation_map))
			for _, entry in track.allocation_map {
				fmt.eprintf("- %v bytes @ %v\n", entry.size, entry.location)
			}
		}
		if len(track.bad_free_array) > 0 {
			fmt.eprintf("=== %v incorrect frees: ===\n", len(track.bad_free_array))
			for entry in track.bad_free_array {
				fmt.eprintf("- %p @ %v\n", entry.memory, entry.location)
			}
		}
		mem.tracking_allocator_destroy(&track)
	}

	ok:=sdl.Init({.VIDEO})
	sdl.CreateWindowAndRenderer("window",w.x,w.y,{},&window,&renderer)
	sdl.SetRenderVSync(renderer,1)

	r:= rand.create_u64(67)
	context.random_generator = rand.default_random_generator(&r)
	generate_level()
	
	loop: for{
		ev: sdl.Event
		for sdl.PollEvent(&ev) {
			#partial switch ev.type {
				case .QUIT:
					break loop
				case .KEY_DOWN:
					if ev.key.scancode == .ESCAPE do break loop
					if ev.key.scancode == .RETURN && next_level do generate_level()
					if ev.key.scancode == ._1 {
						resize_w(1)
					}
					if ev.key.scancode == ._2 {
						resize_w(2)
					}
					if ev.key.scancode == .R {
						dq = {}
						move_progress = 0
						move_dir = nil
						pos = {6,6}
						rand.reset(67)
						generate_level()
					}
					
			}
		}
		resize_w::proc(s:c.int){
			w = s==2?{8*tiles,8*tiles}*2:{8*tiles,8*tiles}
			sdl.SetWindowSize(window,w.x,w.y)
			sdl.SetRenderScale(renderer,f32(s),f32(s))
		}
		key_state := sdl.GetKeyboardState(nil)
		keys_held = nil
		if key_state[sdl.Scancode.UP] || key_state[sdl.Scancode.W]{
			buf_push(.up)
			keys_held += {.up}
		}
		if key_state[sdl.Scancode.RIGHT] || key_state[sdl.Scancode.D]{
			buf_push(.right)
			keys_held += {.right}
		}
		if key_state[sdl.Scancode.DOWN] || key_state[sdl.Scancode.S]{
			buf_push(.down)
			keys_held += {.down}
		}
		if key_state[sdl.Scancode.LEFT] || key_state[sdl.Scancode.A]{
			buf_push(.left)
			keys_held += {.left}
		}

		if move_dir == nil do try_move()
		if move_dir != nil do animate()

		sdl.SetRenderDrawColorFloat(renderer,0,0,0,1)
		sdl.RenderClear(renderer)
		sdl.SetRenderDrawColorFloat(renderer,1,1,1,1)

		render_pos := cast([2]f32)(pos * gs)
		if move_dir != nil{
			render_pos +=  cast([2]f32)(dir_v[move_dir]*{(move_progress),(move_progress)})
		}
		sdl.RenderFillRect(renderer,&sdl.FRect{render_pos.x, render_pos.y, gs, gs})
		sdl.SetRenderDrawColorFloat(renderer,.2,.2,.2,1)
		
		for y in 0..<GRID_SIZE {
			for x in 0..<GRID_SIZE {
				if level[y][x] == .Wall{
					sdl.RenderFillRect(renderer,&sdl.FRect{f32(x)*gs, f32(y)*gs , gs, gs})
				}
				if x == goal.x && y == goal.y{
				sdl.SetRenderDrawColorFloat(renderer,.1,.7,.5,1)
					sdl.RenderFillRect(renderer,&sdl.FRect{f32(goal.x)*gs, f32(goal.y)*gs , gs, gs})
					sdl.SetRenderDrawColorFloat(renderer,.2,.2,.2,1)
				}
			}
		}
		ts::sdl.DEBUG_TEXT_FONT_CHARACTER_SIZE
		sdl.SetRenderDrawColorFloat(renderer,1,1,1,1)
		if pos.x == i32(goal.x) && pos.y == i32(goal.y){
			next_level = true
			sdl.RenderDebugText(renderer, f32(ts*(tiles/2-8)), f32(ts*(tiles/2)), "a winner is you." )
			move_dir = nil
		}
		if next_level do sdl.RenderDebugText(renderer, f32(0), f32(ts*(tiles-1)), "level cleared, press enter for new level" )

		sdl.RenderDebugText(renderer, 0, 0, "press r to reset game" )

		//sdl.RenderDebugText(renderer, 0, 0, "Buffer: " )
		//text_x := ts + ts * f32(8)
		//for i in 0..<dq.count {
		//	item : string
		//	#partial switch dq.data[i] {
		//		case .up: 
		//		sdl.SetRenderDrawColorFloat(renderer, 1,1,0,1)
		//		item = "Up "
		//		case .right: sdl.SetRenderDrawColorFloat(renderer, 0,.6,0,1)
		//		item = "Right "
		//		case .down: sdl.SetRenderDrawColorFloat(renderer, 0,.7,1,1)
		//		item = "Down "
		//		case .left: sdl.SetRenderDrawColorFloat(renderer, 1,0,0,1)
		//		item = "Left "
		//	}
		//	sdl.RenderDebugText(renderer, text_x, 0, strings.clone_to_cstring(item))
		//	text_x += ts * f32(len(item))
		//}
		frame += 1
		free_all()
		sdl.RenderPresent(renderer)

	}
}
try_move :: proc(){
	d: dir
	if ice && move_dir != nil do d = move_dir
	else if dq.count > 0 do d = dq.data[dq.count-1]
	else do return 

	moved := false
	if ice && empty_in_level(dir_v[d]) {
		move_dir = d
		moved = true
	}else{
		if dq.count >= 2 && are_perpendicular({dq.data[dq.count - 1],dq.data[dq.count - 2]}) && old_dir == d{
			d = dq.data[dq.count - 2]
		}
		if empty_in_level(dir_v[d]) {
			move_dir = d
			moved = true
		} else if dq.count >= 2 {
			if are_perpendicular({dq.data[dq.count - 1],dq.data[dq.count - 2]}){
				if d == dq.data[dq.count - 1] do d = dq.data[dq.count - 2]
				else do d = dq.data[dq.count - 1]
			}
			if empty_in_level(dir_v[d]) {
				move_dir = d
				moved = true
			}
		}
	}
	if !moved { 
		remove_unheld()
		move_dir = nil
	}
}
remove_unheld :: proc(){
	if keys_held == nil{
		dq = {}
		return
	}
	if (dq.presence & keys_held) != dq.presence {
		for i := dq.count - 1; i >= 0; i -= 1 {
			if dq.data[i] not_in keys_held {
				buf_remove_at(i)
			}
		}
	}
}

animate :: proc(){
	move_progress += 2
	if move_progress >= gs{
		move_progress = 0
		pos += dir_v[move_dir]
		old_dir = move_dir
		if !ice do move_dir = nil
		if old_dir not_in keys_held {
			buf_remove_item(old_dir)
		}
		try_move()
		remove_unheld()
	}
}

buf_push :: proc(val: dir){
	if val in dq.presence do return
	if dq.count >= 4 do return
	dq.data[dq.count] = val
	dq.count += 1
	dq.presence += {val}
}

buf_remove_at :: proc(index: int) {
	if index < 0 || index >= dq.count do return

	dq.presence -= {dq.data[index]}

	for i := index; i < dq.count - 1; i += 1 {
		dq.data[i] = dq.data[i + 1]
	}
	
	dq.count -= 1
	dq.data[dq.count] = nil
}

buf_remove_item :: proc(val: dir) {
	if val not_in dq.presence do return

	for i := 0; i < dq.count; i += 1 {
		if dq.data[i] == val {
			buf_remove_at(i)
			return
		}
	}
	return
}
are_perpendicular :: proc(presence: bit_set[dir]) -> bool {
	if presence == {.up,    .right} do return true
	if presence == {.right, .down}  do return true
	if presence == {.down,  .left}  do return true
	if presence == {.left,  .up}    do return true
	return false
}

are_opposites :: proc(presence: bit_set[dir]) -> bool {
	if presence == {.left,.right} do return true
	if presence == {.up, .down} do return true
	return false
}