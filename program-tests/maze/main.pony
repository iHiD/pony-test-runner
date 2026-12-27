use "maze"

actor Main
  new create(env: Env) =>
    let maze = Maze(env)

    maze.move()
    maze.turn_left()
    if maze.can_move() then
      walk(maze, 2)
    end
    env.out.print("Finished")

  fun walk(maze: Maze, steps: USize) =>
    var taken: USize = 0
    while taken < steps do
      maze.move()
      taken = taken + 1
    end
