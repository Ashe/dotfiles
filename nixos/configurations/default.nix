{ self, ... }:
{
  lab = self.lib.mkSystem "lab";
  suzuka = self.lib.mkSystem "suzuka";
  tomoe = self.lib.mkSystem "tomoe";
}
