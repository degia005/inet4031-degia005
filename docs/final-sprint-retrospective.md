# Final Sprint Retrospective

**Sprint:** Final (ML & AI track, Local VM)
**Date:** 2026-12-13
**Name:** Dane DeGiacomo

## Individual Reflection (Local VM only)

1. **What did you build?** A small service that reads a ticket title and suggests a category and a severity with a confidence for each, trained on 6,000 fake incidents from a generator I wrote. It runs as its own pod in my k3s cluster, it goes out through OpenTofu and my deploy gate like everything else, and a NetworkPolicy keeps every pod except web from calling it.

2. **What surprised you?** Honestly, how much the 0.956 was hiding. When I wrote 20 titles of my own with different wording, it only got the severity right on 7 of 20 (0.35), so it pretty much learned my templates. Also most of the work wasn't the model at all, it was the image, the limits, the policy and making sure it all comes back on a fresh install. And on the last day Windows kept forcing Hyper-V on, VirtualBox slowed to a crawl and k3s wouldn't even restart, so I moved everything to WSL2.

3. **What would you do next?** Add a lot more wording to the generator, retrain, and only ship it if the hard test set gets better too. I'd also log what the agents actually pick next to what it suggested, since that's the only real way to tell if it's helping.

4. **Which success criteria did you not meet, and why?** I met all five, but criterion 2 can be met while the model still isn't great on real tickets, which is why the service stays advisory only.
