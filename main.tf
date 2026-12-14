terraform {
  required_providers {
    yandex = {
      source  = "yandex-cloud/yandex"
      version = ">= 0.96.0"
    }
  }
  required_version = ">= 0.13"
}

provider "yandex" {
  zone = local.zone
}

locals {
  resource_prefix = "ipiris01"
  zone            = "ru-central1-d"

  network_name = "${local.resource_prefix}-network"
  subnet_name  = "${local.resource_prefix}-subnet"
  disk_name    = "${local.resource_prefix}-docker-engine-boot-disk"
  vm_name      = "${local.resource_prefix}-docker-engine"
  ssh_key      = "~/.ssh/${local.resource_prefix}-docker-engine"
  ssh_key_pub  = "${local.ssh_key}.pub"
}

resource "terraform_data" "ssh_keys_exist" {
  lifecycle {
    precondition {
      condition     = fileexists(local.ssh_key) && fileexists(local.ssh_key_pub)
      error_message = "Private and public SSH-keys must be exist by path: ${local.ssh_key} and ${local.ssh_key_pub}"
    }
  }
}

resource "yandex_vpc_network" "main" {
  name = local.network_name
}

resource "yandex_vpc_subnet" "main" {
  name           = local.subnet_name
  zone           = local.zone
  network_id     = yandex_vpc_network.main.id
  v4_cidr_blocks = ["192.168.10.0/24"]
}

data "yandex_compute_image" "container_optimized" {
  family = "container-optimized-image"
}

resource "yandex_compute_instance" "main" {
  name        = local.vm_name
  hostname    = local.vm_name
  zone        = local.zone
  platform_id = "standard-v3"

  resources {
    cores         = 2
    memory        = 8
    core_fraction = 20
  }

  boot_disk {
    initialize_params {
      name     = local.disk_name
      type     = "network-ssd"
      size     = 25
      image_id = data.yandex_compute_image.container_optimized.id
    }
  }

  lifecycle {
    ignore_changes = [boot_disk[0].initialize_params[0].image_id]
  }

  scheduling_policy {
    preemptible = true
  }

  network_interface {
    subnet_id = yandex_vpc_subnet.main.id
    nat       = true
  }

  metadata = {
    docker-compose = file("${path.module}/docker-compose.yml")
    user-data = templatefile("${path.module}/user-data.txt", {
      ssh_key_pub = file(local.ssh_key_pub)
    })
  }
}

output "ssh_connect_string" {
  value = "ssh -i ${local.ssh_key} yc-user@${yandex_compute_instance.main.network_interface.0.nat_ip_address}"
}

output "app_url" {
  value = "http://${yandex_compute_instance.main.network_interface.0.nat_ip_address}:8080"
}

output "image_id" {
  value = data.yandex_compute_image.container_optimized.id
}
