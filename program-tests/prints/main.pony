use "maze"

actor Main
  new create(env: Env) =>
    let maze = Maze(env)
    env.out.print("before\tthe move")
    maze.move()
    env.out.write("no new line")
    env.out.printv(["one"; "two"])
    let out = env.out
    out.print("through another name")
    env.out
      .print("on two lines")
    maze.move()
