package com.qouver.fond.freelance;

import com.qouver.fond.common.ApiException;
import jakarta.enterprise.context.ApplicationScoped;
import jakarta.inject.Inject;
import jakarta.transaction.Transactional;
import java.util.List;

/**
 * Logika bisnis klien. Satu-satunya lapisan yang @Transactional untuk modul ini.
 */
@ApplicationScoped
public class ClientService {

    @Inject
    ClientRepository repository;

    public List<Client> list() {
        return repository.findAll();
    }

    public Client get(long id) {
        return repository.findById(id).orElseThrow(() -> ApiException.notFound("klien tidak ditemukan"));
    }

    @Transactional
    public Client create(ClientInput in) {
        long id = repository.create(
                in.name(), in.email(), in.phone(), in.address(), in.taxId(), in.defaultCurrency(), in.notes());
        return get(id);
    }

    @Transactional
    public Client update(long id, ClientInput in) {
        if (!repository.update(
                id, in.name(), in.email(), in.phone(), in.address(), in.taxId(), in.defaultCurrency(), in.notes())) {
            throw ApiException.notFound("klien tidak ditemukan");
        }
        return get(id);
    }

    @Transactional
    public void delete(long id) {
        try {
            if (!repository.delete(id)) {
                throw ApiException.notFound("klien tidak ditemukan");
            }
        } catch (org.jooq.exception.IntegrityConstraintViolationException e) {
            // FK: klien masih punya project.
            throw ApiException.conflict("klien masih dipakai (mis. project)");
        }
    }
}
