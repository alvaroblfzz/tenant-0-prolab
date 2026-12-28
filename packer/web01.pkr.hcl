# Worked example: build a PRE-PROVISIONED WEB01 box from the base box + the same
# Ansible, so the image starts with the web stack already in it.
# SKELETON — untested; needs a host with the provider + `packer init`. See README.md.

packer {
  required_plugins {
    vagrant = {
      source  = "github.com/hashicorp/vagrant"
      version = ">= 1.1.0"
    }
    ansible = {
      source  = "github.com/hashicorp/ansible"
      version = ">= 1.1.0"
    }
  }
}

source "vagrant" "web01" {
  source_path  = var.box_linux
  provider     = var.provider
  communicator = "ssh"
  add_force    = true
  box_name     = "purplelab/web01"
  output_dir   = "${var.output_dir}/web01"
}

build {
  name    = "web01"
  sources = ["source.vagrant.web01"]

  provisioner "ansible" {
    playbook_file = "${path.root}/provision-web01.yml"
    user          = "vagrant"
    use_proxy     = false
    # Point Ansible at the repo's config so roles_path resolves the shared roles.
    ansible_env_vars = [
      "ANSIBLE_CONFIG=${path.root}/../ansible.cfg",
      "ANSIBLE_ROLES_PATH=${path.root}/../ansible/vulns/roles:${path.root}/../ansible/deploy/roles",
    ]
    # NOTE: flags baked into an image are STATIC, unlike `vagrant up` (which
    # regenerates them per deploy). This is the OVA trade-off — see README.md.
  }

  # To ALSO emit an OVA (virtualbox only): add the built box and export a throwaway
  # VM. Left as a note because OVA export + Windows eval redistribution has caveats.
  #   post-processor "shell-local" {
  #     inline = [
  #       "vagrant box add purplelab/web01 ${var.output_dir}/web01/package.box --force",
  #       "# then: vagrant up a throwaway from it and `VBoxManage export` to .ova",
  #     ]
  #   }
}
