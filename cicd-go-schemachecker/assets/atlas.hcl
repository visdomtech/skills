env "local" {
  url = "file://migrations"
  dev = "docker://postgres/17.5/dev"
  migration {
    dir = "file://migrations"
  }
}

env "test" {
  url = "file://migrations"
  dev = "docker://postgres/17.5/dev"
  migration {
    dir = "file://migrations"
  }
}
