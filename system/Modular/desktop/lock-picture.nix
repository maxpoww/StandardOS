# desktop/lock-picture — THE LOCK SCREEN'S PICTURE of a new install (Max,
# 2026-12-13: "the lock screen background, same as I'm using on this laptop").
#
# Toan Chu's mountain path in autumn (Unsplash, unsplash.com/photos/YKN_G9L9nMA,
# the Unsplash License: free to use and to ship, no permission needed), made
# 3840 px wide (2.5 MB; the original is 7952 × 5304, 12.9 MB: too much to read
# at a lock on a small machine).
#
# At a path that does not move, /etc/golem/lock.jpg: the installer writes it
# into the owner's settings (lock_background = "picture") and the dock's lock
# screen stands on it until the owner picks another (Controls → Lock screen).
{ ... }:
{
  environment.etc."golem/lock.jpg".source = ./lock-picture.jpg;
}
