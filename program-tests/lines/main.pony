use "maze"

actor Main
  new create(env: Env) =>
    let maze = Maze(env)
    maze.move(); maze.turn_left()
    var total: USize = walk(maze, 2)
    total = total + 1
    var count: USize = 0
    while count < 6000 do
      count = count + 1
    end
    maze.move()

  fun walk(maze: Maze, steps: USize): USize =>
    var taken: USize = 0
    while taken < steps do
      maze.move()
      taken = taken + 1
    end
    taken
