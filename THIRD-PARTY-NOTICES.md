# Third-party notices

Tenant 0 is released under the [MIT License](LICENSE). The repository also carries a
few files written by others, under their own licences, and the lab downloads more
software when it is built.

## Shipped in this repository

**Fonts** (`web/*/src/assets/fonts/*.woff2`), self-hosted so that no page asks the
Internet for anything. All of them are under the
[SIL Open Font License 1.1](https://openfontlicense.org), and each file carries its
copyright notice and its licence in its own metadata:

| Font | Copyright |
|---|---|
| Inter | Copyright 2016 The Inter Project Authors (https://github.com/rsms/inter) |
| JetBrains Mono | Copyright 2020 The JetBrains Mono Project Authors (https://github.com/JetBrains/JetBrainsMono) |
| Playfair Display | Copyright 2017 The Playfair Display Project Authors (https://github.com/clauseggers/Playfair-Display), with Reserved Font Name "Playfair Display" |
| Plus Jakarta Sans | Copyright 2020 The Plus Jakarta Sans Project Authors (https://github.com/tokotype/PlusJakartaSans) |
| Space Grotesk | Copyright 2020 The Space Grotesk Project Authors (https://github.com/floriankarsten/space-grotesk) |

**Stylesheets** (`web/*/src/assets/app.css`), generated with
[Tailwind CSS](https://tailwindcss.com) (MIT License, Copyright (c) Tailwind Labs, Inc.)
from the classes each site uses.

## Downloaded when the lab is built

None of this is redistributed here: Vagrant, Docker and the package managers fetch it
on your computer, and each piece stays under its own terms.

- **Vagrant boxes:** Ubuntu 24.04 (`bento/ubuntu-24.04` or
  `gusztavvargadr/ubuntu-server`) and Microsoft's **evaluation** images of Windows
  Server 2025 and Windows 10 (`gusztavvargadr/windows-server`,
  `gusztavvargadr/windows-10`), under Microsoft's evaluation terms.
- **Container images:** `nginx`, `php`, `mariadb` and `grafana/grafana:8.3.0`. That
  Grafana release is old on purpose: it is the lab's entry point.
- **Software installed in the VMs:** Docker Engine, Ansible and its collections and,
  in the extended profile, SQL Server Express.

## Names

Every company, person, address, phone number and e-mail address in the lab is
invented. Any resemblance to a real one is a coincidence.
