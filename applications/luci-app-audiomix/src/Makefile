all: compile

compile: audiomix-tee

audiomix-tee: audiomix-tee.c
	$(CC) $(CFLAGS) $(LDFLAGS) -o $@ $< -lasound -lpthread

install: compile
	install -d -m0755 $(DESTDIR)/usr/bin
	install -m0755 audiomix-tee $(DESTDIR)/usr/bin/audiomix-tee

clean:
	rm -f audiomix-tee
