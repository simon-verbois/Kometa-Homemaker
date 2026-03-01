<p align="center">
  <a href="https://github.com/simon-verbois/Kometa-Homemaker/graphs/traffic"><img src="https://api.visitorbadge.io/api/visitors?path=https%3A%2F%2Fgithub.com%2Fsimon-verbois%2FKometa-Homemaker&label=Visitors&countColor=26A65B&style=flat" alt="Visitor Count" height="28"/></a>
  <a href="https://github.com/simon-verbois/Kometa-Homemaker/commits/main"><img src="https://img.shields.io/github/last-commit/simon-verbois/Kometa-Homemaker?style=flat" alt="GitHub Last Commit" height="28"/></a>
  <a href="https://github.com/simon-verbois/Kometa-Homemaker/stargazers"><img src="https://img.shields.io/github/stars/simon-verbois/Kometa-Homemaker?style=flat&color=yellow" alt="GitHub Stars" height="28"/></a>
  <a href="https://github.com/simon-verbois/Kometa-Homemaker/issues"><img src="https://img.shields.io/github/issues/simon-verbois/Kometa-Homemaker?style=flat&color=red" alt="GitHub Issues" height="28"/></a>
  <a href="https://github.com/simon-verbois/Kometa-Homemaker/pulls"><img src="https://img.shields.io/github/issues-pr/simon-verbois/Kometa-Homemaker?style=flat&color=blue" alt="GitHub Pull Requests" height="28"/></a>
</p>

# Kometa Homemaker

A dynamic collection rotator and manager designed to work seamlessly alongside [Kometa](https://kometa.wiki/) (formerly Plex Meta Manager).<br>
The objectif of this is to create a Netflix like hub, with random collection, based on Kometa run.


## How it works

**Kometa** is a tool that uses YAML configuration files to build, update, and maintain collections in Plex. However, if you have dozens of collections, displaying all of them at once on your Plex Home Screen can create overwhelming clutter, so that you maybe doesn't even use the display due to that ?

**Kometa Homemaker** acts as a pre-processor for your Kometa YAML files. 
It analyzes your existing collections and allows you to group them using an Ansible-like INI inventory file. Every time it runs, it randomly selects a specific number of collections from each custom group and modifies their visibility attributes (`visible_library`, `visible_home`, `visible_shared`) directly inside your Kometa YAML files. 

When Kometa runs shortly after, it reads these updated YAML files and updates your Plex Home screen as the same time.


## Project tree
```
[sverbois@archlinux Kometa-HomeMaker]$ tree
.
├── compose.yml # Docker configuration file
├── Dockerfile # Build file
├── example # Folder with an example config
│   ├── config.yml # Kometa config file
│   ├── _khm_index_films.ini # Index created by this script
│   ├── _khm_index_series_animes.ini
│   ├── movies.yml
│   └── shows.yml
├── LICENCE
├── README.md
└── script.sh # The script itself
```


## Quick Start

### 1. Requirements
- Docker and Docker Compose installed.
- Your existing Kometa configuration directory containing `config.yml` and your collection YAMLs (e.g., `movies.yml`, `shows.yml`).

### 2. Configurations
- Copy the `.env.sample` to `.env` in the root directory, then edit it (add the same user as Kometa config files)
- You also have to edit the path to kometa config in the compose.yml file.

### 3. Usage
- You first need to run with the generate command (`COMMAND=generate` in the .env), this step will generate index file in the same folder as where are the kometa config.
- Then you need to edit these index files to customize what this script will do (read the example folder).
- When its edited, run the script with the apply setting (`COMMAND=apply` in the .env)
- FYI, start by reading the config.yml -> movies.yml -> _khm_index_films.ini
- For now, there is no cron system in it, this will be added soon, so if you want it automatic, add a cron on your system directly or a script.

### 4. To go futher
- By default Plex will display the collection in the order they appear to him for the time. If you want to custom the order of them on the hub (home page), then you have to move them manually.
`Plex settings -> On the left panel, at the bottom -> Librairies -> Manage recommendations (display on mouse over), and drag them with the burger button on the left, if they not appear thats because they have never been displayed in the past`
- In a close futur, this will be automatically and dynamically done by the script (check the To Do list)

## To Do
- Integrate automatic hubs order on Plex (via the API)
```
https://developer.plex.tv/pms/#tag/Hubs/operation/hubsSectionsSectionManagePostSlash
https://{IP-description}.{identifier}.plex.direct:{port}/hubs/sections/{sectionId}/manage/move
```
- Integrate cron system inside the container
- (If enough demands) Build a small webui to allow easier configuration and manual script run from it


## Disclaimer

This is a personal automation script I use on my home server to modify the Kometa configuration automatically. I'm sharing it with the community as-is, without any warranty or guarantee of maintenance.

Although I was the original developer of this project, I modified it to make it accessible to others with the help of a self-hosted Mistral AI model in response to some recent demand.