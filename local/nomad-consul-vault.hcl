data_dir  = "/Users/louie/github/nomad-contextforge-stack/.nomad"
bind_addr = "127.0.0.1"
log_level = "INFO"

addresses {
  http = "0.0.0.0"
  rpc  = "127.0.0.1"
  serf = "127.0.0.1"
}

server {
  enabled          = true
  bootstrap_expect = 1
}

client {
  enabled = true

  options = {
    "driver.raw_exec.enable" = "1"
  }
}

plugin "raw_exec" {
  config {
    enabled = true
  }
}

consul {
  address          = "127.0.0.1:8500"
  auto_advertise   = true
  client_auto_join = true
  server_auto_join = true
}

vault {
  enabled = true
  address = "http://127.0.0.1:8200"

  default_identity {
    aud = ["vault.io"]
    ttl = "1h"
  }
}
