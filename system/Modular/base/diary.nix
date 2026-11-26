# base/diary — GOLEM'S DIARY: what it did on this computer, when, why, and
# how to undo it.
#
# Golem works in the background — it installs what the owner asked for,
# takes the night's update, cleans, goes back from a version that crashed.
# Most of it was silent, and what was said (a notification) was gone once
# read. The diary is the record: one line for each thing done, kept on this
# computer and nowhere else.
#
#   /var/lib/golem-diary/diary.jsonl     one JSON object a line:
#     at      when (seconds since 1970)
#     job     which of Golem's jobs: apps, modules, update, browser, clean,
#             back, hold, network, setup, other
#     who     golem (by itself: a schedule, an event) · you (the owner
#             asked) · ai
#     ok      false when it did not work
#     what    the message, in English with holes — the KEY the reader
#             translates (the same catalogues as golem-say), and its values
#     why     a second message, when there is a why to give
#     undo    { kind, name? }: how it can be undone, as a kind of a closed
#             list. Never a command: the reader (the dock's Golem page) has
#             its own way for each kind, the one the owner already has.
#
# IT ONLY ADDS. Root's jobs write through `golem-diary`, which has no word to
# change a line or to remove one. The owner READS it (the `diary` command,
# the dock's Golem page) and no other account does: the lines will one day
# hold what the owner asked an AI to do. The owner is let in BY NAME (an
# access list on the folder, handed down to every file made in it): it holds
# from the moment the system is switched, where a group would have waited
# for the next login.
#
# NO TELEMETRY: this file is the owner's own, and nothing sends it anywhere.
{ config, pkgs, lib, ... }:

let
  golemSay = pkgs.callPackage ../../i18n/golem-say.nix { };
  owner = config.standard.owner;
  inherit (import ./diary-commands.nix { inherit pkgs lib golemSay; }) write read;
in
{
  options.standard.diary.command = lib.mkOption {
    type = lib.types.package;
    internal = true;
    readOnly = true;
    default = write;
    description = "golem-diary: one line more in Golem's diary (root's jobs).";
  };

  config = {
    environment.systemPackages = [ write read ];

    # Root's folder; the owner may look in and read, by name. The second
    # line is for the files made from now on, the third for those there.
    systemd.tmpfiles.rules = [
      "d /var/lib/golem-diary 0750 root root -"
      "a+ /var/lib/golem-diary - - - - u:${owner}:r-x,d:u:${owner}:r--"
      "a+ /var/lib/golem-diary/diary*.jsonl - - - - u:${owner}:r--"
      # (The writer's lock is root's alone, in /run, since 2026-11-25: the
      # one an older writer left here, in the folder the owner may read, goes.)
      "r /var/lib/golem-diary/.lock"
    ];

    # THE WORDS of every line, for a reader that is not golem-say (the dock's
    # Golem page): the same catalogues, at a place that does not move.
    environment.etc."golem/say".source = builtins.path {
      name = "golem-say-catalogues";
      path = ../../i18n;
      filter = path: type: type == "regular" && lib.hasSuffix ".json" path;
    };
  };
}
