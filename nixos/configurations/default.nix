{ self, ... }:
{
  edge = self.lib.mkSystem "edge";
  lab = self.lib.mkSystem "lab";
  tomoe = self.lib.mkSystem "tomoe";
}
