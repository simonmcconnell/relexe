import Config

config :relexe_probe, value: System.get_env("PROBE_VALUE", "runtime default")
