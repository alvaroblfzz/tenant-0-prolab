# Shared variables for the Packer skeleton. Keep the base boxes in sync with the
# Vagrantfile so prebuilt images start from the same place as `vagrant up`.

variable "box_linux" {
  type        = string
  default     = "bento/ubuntu-24.04"
  description = "Base Vagrant box for the Linux hosts (same as the Vagrantfile)."
}

variable "box_winsrv" {
  type        = string
  default     = "gusztavvargadr/windows-server"
  description = "Base box for the Windows Server hosts (DC01)."
}

variable "box_win10" {
  type        = string
  default     = "gusztavvargadr/windows-10"
  description = "Base box for the Windows 10 workstation (WS01)."
}

variable "provider" {
  type        = string
  default     = "virtualbox"
  description = "Vagrant provider to build with (virtualbox or vmware_desktop)."
}

variable "output_dir" {
  type        = string
  default     = "output"
  description = "Where the built boxes are written (git-ignored)."
}
