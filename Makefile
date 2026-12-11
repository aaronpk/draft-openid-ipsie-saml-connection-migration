# Extra pages published next to the draft: the illustrated walkthrough, and redirects
# from the draft's two earlier file names.
GHPAGES_EXTRA := draft-parecki-oauth-saml-connection-migration.html draft-parecki-openid-saml-connection-migration.html walkthrough.html

LIBDIR := lib
-include $(LIBDIR)/main.mk

$(LIBDIR)/main.mk:
ifneq (,$(shell grep "path *= *$(LIBDIR)" .gitmodules 2>/dev/null))
	git submodule sync
	git submodule update --init
else
ifneq (,$(wildcard $(ID_TEMPLATE_HOME)))
	ln -s "$(ID_TEMPLATE_HOME)" $(LIBDIR)
else
	git clone -q --depth 10 -b main \
	    https://github.com/martinthomson/i-d-template $(LIBDIR)
endif
endif
