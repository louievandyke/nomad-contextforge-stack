ui            = true
disable_mlock = true

listener "tcp" {
  address     = "127.0.0.1:8200"
  tls_disable = true
}

storage "file" {
  path = "/Users/louie/github/nomad-contextforge-stack/.vault/data"
}
